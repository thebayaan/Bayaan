//! Canonical 14 Reading Themes (7 light + 7 dark) and Mushaf highlight/tint palette.
//!
//! Matches `origin/develop` (`constants/readingThemes.ts`, `constants/mushafAllahHighlight.ts`,
//! `constants/tajweedColors.ts`, `types/verse-annotations.ts`, and `store/mushafSettingsStore.ts`)
//! verbatim so Rust, Swift, and Kotlin share a single source of truth.

use serde::{Deserialize, Serialize};

/// Number of canonical light reading themes.
pub const LIGHT_READING_THEME_COUNT: usize = 7;

/// Number of canonical dark reading themes.
pub const DARK_READING_THEME_COUNT: usize = 7;

/// Total number of canonical reading themes (7 light + 7 dark).
pub const TOTAL_READING_THEMES: usize = 14;

/// Default light reading theme ID (`mushafSettingsStore.ts`).
pub const DEFAULT_LIGHT_THEME_ID: &str = "default";

/// Default dark reading theme ID (`mushafSettingsStore.ts`).
pub const DEFAULT_DARK_THEME_ID: &str = "dark-default";

/// Persistent bookmark highlight tint (`types/verse-annotations.ts`: `rgba(64, 190, 190, 0.34)`).
pub const BOOKMARK_HIGHLIGHT_HEX: &str = "#40BEBE";

/// Packed `0xAARRGGBB` equivalent of `rgba(64, 190, 190, 0.34)`.
pub const BOOKMARK_HIGHLIGHT_ARGB: u32 = 0x5740_BEBE;

/// Whole-word rewayah difference tint (`constants/tajweedColors.ts`: `rgba(255, 107, 53, 0.3)`).
pub const REWAYAH_DIFF_HIGHLIGHT_HEX: &str = "#FF6B35";

/// Packed `0xAARRGGBB` equivalent of `rgba(255, 107, 53, 0.3)`.
pub const REWAYAH_DIFF_HIGHLIGHT_ARGB: u32 = 0x4DFF_6B35;

/// Canonical verse highlight palette entry (`types/verse-annotations.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct VerseHighlightPaletteEntry {
    pub id: String,
    pub rgba_css: String,
    pub rgb_hex: String,
    pub argb: u32,
    pub is_bookmark_tint: bool,
}

/// All 5 user-selectable verse highlight colors (`yellow`, `green`, `blue`, `orange`, `purple`)
/// plus the dedicated bookmark teal (`#40BEBE`, `rgba(64, 190, 190, 0.34)`), matching
/// `types/verse-annotations.ts` verbatim.
pub const VERSE_HIGHLIGHT_COLORS: [(&str, &str, &str, u32); 5] = [
    ("yellow", "rgba(255, 243, 176, 0.3)", "#FFF3B0", 0x4DFF_F3B0),
    ("green", "rgba(184, 240, 192, 0.3)", "#B8F0C0", 0x4DB8_F0C0),
    ("blue", "rgba(176, 212, 255, 0.3)", "#B0D4FF", 0x4DB0_D4FF),
    ("orange", "rgba(255, 212, 176, 0.3)", "#FFD4B0", 0x4DFF_D4B0),
    ("purple", "rgba(212, 176, 255, 0.3)", "#D4B0FF", 0x4DD4_B0FF),
];

/// Returns the 5 user-selectable verse highlight palette entries plus the dedicated bookmark teal tint.
pub fn all_verse_highlight_colors() -> Vec<VerseHighlightPaletteEntry> {
    let mut out: Vec<VerseHighlightPaletteEntry> = VERSE_HIGHLIGHT_COLORS
        .iter()
        .map(
            |&(id, rgba_css, rgb_hex, argb)| VerseHighlightPaletteEntry {
                id: id.to_owned(),
                rgba_css: rgba_css.to_owned(),
                rgb_hex: rgb_hex.to_owned(),
                argb,
                is_bookmark_tint: false,
            },
        )
        .collect();
    out.push(VerseHighlightPaletteEntry {
        id: "bookmark".to_owned(),
        rgba_css: "rgba(64, 190, 190, 0.34)".to_owned(),
        rgb_hex: BOOKMARK_HIGHLIGHT_HEX.to_owned(),
        argb: BOOKMARK_HIGHLIGHT_ARGB,
        is_bookmark_tint: true,
    });
    out
}

/// Light/dark appearance mode of a reading theme.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum ReadingThemeMode {
    Light,
    Dark,
}

/// Canonical reading theme definition exported across UniFFI to Swift & Kotlin.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ReadingThemeDef {
    /// Stable theme identifier (`"default"`, `"parchment"`, ..., `"dark-amber"`).
    pub id: String,
    /// English display name (`"Cream"`, `"Parchment"`, ..., `"Amber"`).
    pub name: String,
    /// Localization key in `bayaan-i18n` (`"content:readingThemes.<key>"`).
    pub name_key: String,
    /// Light or dark mode.
    pub mode: ReadingThemeMode,
    /// Convenience boolean matching `mode == ReadingThemeMode::Dark`.
    pub is_dark: bool,
    /// Positional light/dark counterpart ID (`default` <-> `dark-default`, etc.).
    pub paired_theme_id: String,
    /// Primary page background hex (`#rrggbb`).
    pub background_hex: String,
    /// Secondary surface / chrome background hex (`#rrggbb`).
    pub background_secondary_hex: String,
    /// Primary Quran / body text hex (`#rrggbb`).
    pub text_hex: String,
    /// Secondary / muted caption text hex (`#rrggbb`).
    pub text_secondary_hex: String,
    /// Card / elevated container background hex (`#rrggbb`).
    pub card_hex: String,
    /// Theme-coordinated primary tint / interactive accent hex (`#rrggbb`).
    pub accent_hex: String,
    /// Theme-coordinated active verse / playback highlight hex (`#rrggbb`).
    pub highlight_tint_hex: String,
    /// Bookmark indicator tint hex (`#40BEBE` matching `BOOKMARK_HIGHLIGHT_COLOR`).
    pub bookmark_tint_hex: String,
    /// Packed `0xFFRRGGBB` primary background for direct CoreGraphics / Android Compose use.
    pub background_argb: u32,
    /// Packed `0xFFRRGGBB` secondary background.
    pub background_secondary_argb: u32,
    /// Packed `0xFFRRGGBB` primary text.
    pub text_argb: u32,
    /// Packed `0xFFRRGGBB` secondary text.
    pub text_secondary_argb: u32,
    /// Packed `0xFFRRGGBB` card background.
    pub card_argb: u32,
    /// Packed `0xFFRRGGBB` accent tint.
    pub accent_argb: u32,
    /// Packed `0xAARRGGBB` active-verse highlight tint.
    pub highlight_tint_argb: u32,
}

/// Allah/Rabb name highlight color option (`constants/mushafAllahHighlight.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum AllahNameHighlightColor {
    Gold,
    Emerald,
    Blue,
    Rose,
}

impl AllahNameHighlightColor {
    /// All 4 options in picker order.
    pub const ALL: [Self; 4] = [Self::Gold, Self::Emerald, Self::Blue, Self::Rose];

    pub const fn as_id(self) -> &'static str {
        match self {
            Self::Gold => "gold",
            Self::Emerald => "emerald",
            Self::Blue => "blue",
            Self::Rose => "rose",
        }
    }

    pub const fn i18n_key(self) -> &'static str {
        match self {
            Self::Gold => "content:allahHighlight.gold",
            Self::Emerald => "content:allahHighlight.emerald",
            Self::Blue => "content:allahHighlight.blue",
            Self::Rose => "content:allahHighlight.rose",
        }
    }

    pub const fn light_hex(self) -> &'static str {
        match self {
            Self::Gold => "#A86A00",
            Self::Emerald => "#1F7A52",
            Self::Blue => "#2B6CB0",
            Self::Rose => "#C05669",
        }
    }

    pub const fn dark_hex(self) -> &'static str {
        match self {
            Self::Gold => "#F6C453",
            Self::Emerald => "#68D391",
            Self::Blue => "#63B3ED",
            Self::Rose => "#FC8181",
        }
    }

    pub const fn hex_for_mode(self, is_dark: bool) -> &'static str {
        if is_dark {
            self.dark_hex()
        } else {
            self.light_hex()
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "gold" => Some(Self::Gold),
            "emerald" => Some(Self::Emerald),
            "blue" => Some(Self::Blue),
            "rose" => Some(Self::Rose),
            _ => None,
        }
    }
}

/// Static compile-time metadata for one canonical reading theme.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StaticReadingTheme {
    pub id: &'static str,
    pub name: &'static str,
    pub name_key: &'static str,
    pub mode: ReadingThemeMode,
    pub paired_theme_id: &'static str,
    pub background_hex: &'static str,
    pub background_secondary_hex: &'static str,
    pub text_hex: &'static str,
    pub text_secondary_hex: &'static str,
    pub card_hex: &'static str,
    pub accent_hex: &'static str,
    pub highlight_tint_hex: &'static str,
    pub background_argb: u32,
    pub background_secondary_argb: u32,
    pub text_argb: u32,
    pub text_secondary_argb: u32,
    pub card_argb: u32,
    pub accent_argb: u32,
    pub highlight_tint_argb: u32,
}

impl StaticReadingTheme {
    /// Converts this static record into the UniFFI-exportable [`ReadingThemeDef`].
    pub fn to_def(&self) -> ReadingThemeDef {
        ReadingThemeDef {
            id: self.id.to_owned(),
            name: self.name.to_owned(),
            name_key: self.name_key.to_owned(),
            mode: self.mode,
            is_dark: self.mode == ReadingThemeMode::Dark,
            paired_theme_id: self.paired_theme_id.to_owned(),
            background_hex: self.background_hex.to_owned(),
            background_secondary_hex: self.background_secondary_hex.to_owned(),
            text_hex: self.text_hex.to_owned(),
            text_secondary_hex: self.text_secondary_hex.to_owned(),
            card_hex: self.card_hex.to_owned(),
            accent_hex: self.accent_hex.to_owned(),
            highlight_tint_hex: self.highlight_tint_hex.to_owned(),
            bookmark_tint_hex: BOOKMARK_HIGHLIGHT_HEX.to_owned(),
            background_argb: self.background_argb,
            background_secondary_argb: self.background_secondary_argb,
            text_argb: self.text_argb,
            text_secondary_argb: self.text_secondary_argb,
            card_argb: self.card_argb,
            accent_argb: self.accent_argb,
            highlight_tint_argb: self.highlight_tint_argb,
        }
    }
}

/// All 7 canonical light reading themes in exact `LIGHT_READING_THEMES` order.
pub const LIGHT_READING_THEMES: [StaticReadingTheme; LIGHT_READING_THEME_COUNT] = [
    StaticReadingTheme {
        id: "default",
        name: "Cream",
        name_key: "content:readingThemes.default",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "dark-default",
        background_hex: "#f4f3ec",
        background_secondary_hex: "#edebe3",
        text_hex: "#06151C",
        text_secondary_hex: "#052c39",
        card_hex: "#dcdeda",
        accent_hex: "#0a7ea4",
        highlight_tint_hex: "#FFF3B0",
        background_argb: 0xFFF4_F3EC,
        background_secondary_argb: 0xFFED_EBE3,
        text_argb: 0xFF06_151C,
        text_secondary_argb: 0xFF05_2C39,
        card_argb: 0xFFDC_DEDA,
        accent_argb: 0xFF0A_7EA4,
        highlight_tint_argb: 0x4DFF_F3B0,
    },
    StaticReadingTheme {
        id: "parchment",
        name: "Parchment",
        name_key: "content:readingThemes.parchment",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "dark-sepia",
        background_hex: "#f5e6c8",
        background_secondary_hex: "#eddcba",
        text_hex: "#2c1810",
        text_secondary_hex: "#5a3a28",
        card_hex: "#e5d4b2",
        accent_hex: "#8b5a2b",
        highlight_tint_hex: "#FFE49E",
        background_argb: 0xFFF5_E6C8,
        background_secondary_argb: 0xFFED_DCBA,
        text_argb: 0xFF2C_1810,
        text_secondary_argb: 0xFF5A_3A28,
        card_argb: 0xFFE5_D4B2,
        accent_argb: 0xFF8B_5A2B,
        highlight_tint_argb: 0x4DFF_E49E,
    },
    StaticReadingTheme {
        id: "white",
        name: "White",
        name_key: "content:readingThemes.white",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "oled",
        background_hex: "#ffffff",
        background_secondary_hex: "#f5f5f5",
        text_hex: "#1a1a1a",
        text_secondary_hex: "#666666",
        card_hex: "#eeeeee",
        accent_hex: "#0a7ea4",
        highlight_tint_hex: "#FFF3B0",
        background_argb: 0xFFFF_FFFF,
        background_secondary_argb: 0xFFF5_F5F5,
        text_argb: 0xFF1A_1A1A,
        text_secondary_argb: 0xFF66_6666,
        card_argb: 0xFFEE_EEEE,
        accent_argb: 0xFF0A_7EA4,
        highlight_tint_argb: 0x4DFF_F3B0,
    },
    StaticReadingTheme {
        id: "sage",
        name: "Sage",
        name_key: "content:readingThemes.sage",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "dark-sage",
        background_hex: "#e8ebe4",
        background_secondary_hex: "#dfe3db",
        text_hex: "#1c2b1e",
        text_secondary_hex: "#4a5c4e",
        card_hex: "#d5d9d0",
        accent_hex: "#2d6a4f",
        highlight_tint_hex: "#B8F0C0",
        background_argb: 0xFFE8_EBE4,
        background_secondary_argb: 0xFFDF_E3DB,
        text_argb: 0xFF1C_2B1E,
        text_secondary_argb: 0xFF4A_5C4E,
        card_argb: 0xFFD5_D9D0,
        accent_argb: 0xFF2D_6A4F,
        highlight_tint_argb: 0x4DB8_F0C0,
    },
    StaticReadingTheme {
        id: "rose",
        name: "Rose",
        name_key: "content:readingThemes.rose",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "charcoal",
        background_hex: "#f5ece8",
        background_secondary_hex: "#ede2dd",
        text_hex: "#241a18",
        text_secondary_hex: "#6b4f47",
        card_hex: "#e3d8d3",
        accent_hex: "#a45063",
        highlight_tint_hex: "#FFD4B0",
        background_argb: 0xFFF5_ECE8,
        background_secondary_argb: 0xFFED_E2DD,
        text_argb: 0xFF24_1A18,
        text_secondary_argb: 0xFF6B_4F47,
        card_argb: 0xFFE3_D8D3,
        accent_argb: 0xFFA4_5063,
        highlight_tint_argb: 0x4DFF_D4B0,
    },
    StaticReadingTheme {
        id: "cool",
        name: "Cool Gray",
        name_key: "content:readingThemes.cool",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "indigo",
        background_hex: "#eef0f2",
        background_secondary_hex: "#e4e7ea",
        text_hex: "#1a1d21",
        text_secondary_hex: "#5a5f66",
        card_hex: "#d9dce0",
        accent_hex: "#2b6cb0",
        highlight_tint_hex: "#B0D4FF",
        background_argb: 0xFFEE_F0F2,
        background_secondary_argb: 0xFFE4_E7EA,
        text_argb: 0xFF1A_1D21,
        text_secondary_argb: 0xFF5A_5F66,
        card_argb: 0xFFD9_DCE0,
        accent_argb: 0xFF2B_6CB0,
        highlight_tint_argb: 0x4DB0_D4FF,
    },
    StaticReadingTheme {
        id: "sand",
        name: "Sand",
        name_key: "content:readingThemes.sand",
        mode: ReadingThemeMode::Light,
        paired_theme_id: "dark-amber",
        background_hex: "#f0d59a",
        background_secondary_hex: "#e8c888",
        text_hex: "#1a0800",
        text_secondary_hex: "#5c3418",
        card_hex: "#e0c07a",
        accent_hex: "#9c5700",
        highlight_tint_hex: "#FFD4B0",
        background_argb: 0xFFF0_D59A,
        background_secondary_argb: 0xFFE8_C888,
        text_argb: 0xFF1A_0800,
        text_secondary_argb: 0xFF5C_3418,
        card_argb: 0xFFE0_C07A,
        accent_argb: 0xFF9C_5700,
        highlight_tint_argb: 0x4DFF_D4B0,
    },
];

/// All 7 canonical dark reading themes in exact `DARK_READING_THEMES` order
/// (positionally paired with [`LIGHT_READING_THEMES`]).
pub const DARK_READING_THEMES: [StaticReadingTheme; DARK_READING_THEME_COUNT] = [
    StaticReadingTheme {
        id: "dark-default",
        name: "Dark Navy",
        name_key: "content:readingThemes.darkDefault",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "default",
        background_hex: "#050b10",
        background_secondary_hex: "#06151C",
        text_hex: "#ffffff",
        text_secondary_hex: "#B0B0B0",
        card_hex: "#050b10",
        accent_hex: "#38bdf8",
        highlight_tint_hex: "#FFF3B0",
        background_argb: 0xFF05_0B10,
        background_secondary_argb: 0xFF06_151C,
        text_argb: 0xFFFF_FFFF,
        text_secondary_argb: 0xFFB0_B0B0,
        card_argb: 0xFF05_0B10,
        accent_argb: 0xFF38_BDF8,
        highlight_tint_argb: 0x4DFF_F3B0,
    },
    StaticReadingTheme {
        id: "dark-sepia",
        name: "Dark Sepia",
        name_key: "content:readingThemes.darkSepia",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "parchment",
        background_hex: "#140f0a",
        background_secondary_hex: "#1c1610",
        text_hex: "#d4c4a8",
        text_secondary_hex: "#8a7a60",
        card_hex: "#140f0a",
        accent_hex: "#d4a359",
        highlight_tint_hex: "#FFE49E",
        background_argb: 0xFF14_0F0A,
        background_secondary_argb: 0xFF1C_1610,
        text_argb: 0xFFD4_C4A8,
        text_secondary_argb: 0xFF8A_7A60,
        card_argb: 0xFF14_0F0A,
        accent_argb: 0xFFD4_A359,
        highlight_tint_argb: 0x4DFF_E49E,
    },
    StaticReadingTheme {
        id: "oled",
        name: "True Black",
        name_key: "content:readingThemes.oled",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "white",
        background_hex: "#000000",
        background_secondary_hex: "#0a0a0a",
        text_hex: "#e8e8e8",
        text_secondary_hex: "#808080",
        card_hex: "#000000",
        accent_hex: "#ffffff",
        highlight_tint_hex: "#FFF3B0",
        background_argb: 0xFF00_0000,
        background_secondary_argb: 0xFF0A_0A0A,
        text_argb: 0xFFE8_E8E8,
        text_secondary_argb: 0xFF80_8080,
        card_argb: 0xFF00_0000,
        accent_argb: 0xFFFF_FFFF,
        highlight_tint_argb: 0x4DFF_F3B0,
    },
    StaticReadingTheme {
        id: "dark-sage",
        name: "Dark Sage",
        name_key: "content:readingThemes.darkSage",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "sage",
        background_hex: "#141a16",
        background_secondary_hex: "#1a221c",
        text_hex: "#c0ccc2",
        text_secondary_hex: "#6e7e70",
        card_hex: "#141a16",
        accent_hex: "#68d391",
        highlight_tint_hex: "#B8F0C0",
        background_argb: 0xFF14_1A16,
        background_secondary_argb: 0xFF1A_221C,
        text_argb: 0xFFC0_CCC2,
        text_secondary_argb: 0xFF6E_7E70,
        card_argb: 0xFF14_1A16,
        accent_argb: 0xFF68_D391,
        highlight_tint_argb: 0x4DB8_F0C0,
    },
    StaticReadingTheme {
        id: "charcoal",
        name: "Charcoal",
        name_key: "content:readingThemes.charcoal",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "rose",
        background_hex: "#1a1a1a",
        background_secondary_hex: "#222222",
        text_hex: "#e0e0e0",
        text_secondary_hex: "#888888",
        card_hex: "#1a1a1a",
        accent_hex: "#d4d4d4",
        highlight_tint_hex: "#FFD4B0",
        background_argb: 0xFF1A_1A1A,
        background_secondary_argb: 0xFF22_2222,
        text_argb: 0xFFE0_E0E0,
        text_secondary_argb: 0xFF88_8888,
        card_argb: 0xFF1A_1A1A,
        accent_argb: 0xFFD4_D4D4,
        highlight_tint_argb: 0x4DFF_D4B0,
    },
    StaticReadingTheme {
        id: "indigo",
        name: "Indigo",
        name_key: "content:readingThemes.indigo",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "cool",
        background_hex: "#0e0c18",
        background_secondary_hex: "#141120",
        text_hex: "#d8d4e8",
        text_secondary_hex: "#7a74a0",
        card_hex: "#0e0c18",
        accent_hex: "#a78bfa",
        highlight_tint_hex: "#D4B0FF",
        background_argb: 0xFF0E_0C18,
        background_secondary_argb: 0xFF14_1120,
        text_argb: 0xFFD8_D4E8,
        text_secondary_argb: 0xFF7A_74A0,
        card_argb: 0xFF0E_0C18,
        accent_argb: 0xFFA7_8BFA,
        highlight_tint_argb: 0x4DD4_B0FF,
    },
    StaticReadingTheme {
        id: "dark-amber",
        name: "Dark Amber",
        name_key: "content:readingThemes.darkAmber",
        mode: ReadingThemeMode::Dark,
        paired_theme_id: "sand",
        background_hex: "#150e04",
        background_secondary_hex: "#1e1508",
        text_hex: "#e8d4a8",
        text_secondary_hex: "#8a6e48",
        card_hex: "#150e04",
        accent_hex: "#f6c453",
        highlight_tint_hex: "#FFD4B0",
        background_argb: 0xFF15_0E04,
        background_secondary_argb: 0xFF1E_1508,
        text_argb: 0xFFE8_D4A8,
        text_secondary_argb: 0xFF8A_6E48,
        card_argb: 0xFF15_0E04,
        accent_argb: 0xFFF6_C453,
        highlight_tint_argb: 0x4DFF_D4B0,
    },
];

/// Returns all 14 canonical reading themes (7 light followed by 7 dark,
/// matching `ALL_READING_THEMES` in `constants/readingThemes.ts`).
pub fn all_reading_themes() -> Vec<ReadingThemeDef> {
    LIGHT_READING_THEMES
        .iter()
        .chain(DARK_READING_THEMES.iter())
        .map(StaticReadingTheme::to_def)
        .collect()
}

/// Returns the 7 canonical light reading themes.
pub fn light_reading_themes() -> Vec<ReadingThemeDef> {
    LIGHT_READING_THEMES
        .iter()
        .map(StaticReadingTheme::to_def)
        .collect()
}

/// Returns the 7 canonical dark reading themes.
pub fn dark_reading_themes() -> Vec<ReadingThemeDef> {
    DARK_READING_THEMES
        .iter()
        .map(StaticReadingTheme::to_def)
        .collect()
}

/// Looks up a static reading theme by ID (`"default"`, `"dark-sepia"`, `"oled"`, etc.).
pub fn static_reading_theme_by_id(id: &str) -> Option<&'static StaticReadingTheme> {
    LIGHT_READING_THEMES
        .iter()
        .chain(DARK_READING_THEMES.iter())
        .find(|t| t.id == id)
}

/// Looks up a reading theme definition by ID.
pub fn reading_theme_by_id(id: &str) -> Option<ReadingThemeDef> {
    static_reading_theme_by_id(id).map(StaticReadingTheme::to_def)
}

/// Resolves a theme ID or falls back to the canonical light (`"default"`) or dark (`"dark-default"`) theme.
pub fn resolve_reading_theme(id: &str, prefer_dark: bool) -> ReadingThemeDef {
    if let Some(found) = static_reading_theme_by_id(id) {
        return found.to_def();
    }
    if prefer_dark {
        DARK_READING_THEMES[0].to_def()
    } else {
        LIGHT_READING_THEMES[0].to_def()
    }
}

/// Surah rendered inside the Reading Theme live preview card (`ReadingThemeContent.tsx`: Surah 114, An-Nas).
pub const READING_THEME_PREVIEW_SURAH: u16 = 114;

/// Number of verses rendered in the Reading Theme live preview card (`114:1`..`114:6`).
pub const READING_THEME_PREVIEW_VERSE_COUNT: u16 = 6;

/// Arabic preview letter rendered on each theme chip (`ReadingThemeContent.tsx`: U+0628 `'ب'`).
pub const READING_THEME_CHIP_PREVIEW_LETTER: &str = "\u{0628}";

/// RGB sum (`R + G + B`) threshold below which unselected dark theme chips receive a subtle
/// `rgba(255,255,255,0.12)` outline (`ReadingThemeContent.tsx:219-241`).
pub const DARK_CHIP_BORDER_RGB_SUM_THRESHOLD: u16 = 120;

/// Returns the positionally paired light/dark counterpart ID for a canonical reading theme ID.
pub fn paired_reading_theme_id(id: &str) -> Option<&'static str> {
    static_reading_theme_by_id(id).map(|t| t.paired_theme_id)
}

/// Switches a reading theme ID to `target_mode` using the exact positional auto-pairing rule
/// (`components/ReadingThemeContent.tsx:131-161`): switching light<->dark selects the counterpart
/// at the same `0..6` index; keeping the same mode preserves the current theme; unknown IDs fall
/// back to the target mode's index-0 default (`"default"` / `"dark-default"`).
pub fn switch_reading_theme_mode(
    current_id: &str,
    target_mode: ReadingThemeMode,
) -> ReadingThemeDef {
    if let Some(current) = static_reading_theme_by_id(current_id) {
        if current.mode == target_mode {
            return current.to_def();
        }
        if let Some(paired) = static_reading_theme_by_id(current.paired_theme_id) {
            return paired.to_def();
        }
    }
    match target_mode {
        ReadingThemeMode::Light => LIGHT_READING_THEMES[0].to_def(),
        ReadingThemeMode::Dark => DARK_READING_THEMES[0].to_def(),
    }
}

/// Returns `true` when `background_argb`'s `(R + G + B) < 120`, meaning an unselected theme chip
/// needs a subtle light border (`rgba(255, 255, 255, 0.12)`) for dark-mode visibility.
pub const fn needs_dark_chip_subtle_border(background_argb: u32) -> bool {
    let r = ((background_argb >> 16) & 0xFF) as u16;
    let g = ((background_argb >> 8) & 0xFF) as u16;
    let b = (background_argb & 0xFF) as u16;
    (r + g + b) < DARK_CHIP_BORDER_RGB_SUM_THRESHOLD
}

/// Returns the authoritative localized English display label (`en/content.json::readingThemes.*`)
/// for a canonical reading theme ID.
pub fn reading_theme_english_label(id: &str) -> Option<&'static str> {
    match id {
        "default" => Some("Cream"),
        "parchment" => Some("Parchment"),
        "white" => Some("White"),
        "sage" => Some("Sage"),
        "rose" => Some("Rose"),
        "cool" => Some("Cool Gray"),
        "sand" => Some("Sand"),
        "dark-default" => Some("Dark Navy"),
        "dark-sepia" => Some("Dark Sepia"),
        "oled" => Some("True Black"),
        "dark-sage" => Some("Dark Sage"),
        "charcoal" => Some("Charcoal"),
        "indigo" => Some("Indigo"),
        "dark-amber" => Some("Dark Amber"),
        _ => None,
    }
}
