//! Reading-theme table (UI_DESIGN_SPEC §1.3) and share-card palettes (§1.7).
//!
//! Colors are packed `0xAARRGGBB` (`u32`), which maps straight onto `android.graphics.Color`
//! ints (`toInt()` on the Kotlin side) without any string parsing on the phone.

use serde::{Deserialize, Serialize};

/// Light / dark classification of a reading theme or card palette.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ThemeMode {
    Light,
    Dark,
}

/// One of the 14 app-wide reading themes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ReadingTheme {
    pub id: String,
    pub name: String,
    pub mode: ThemeMode,
    pub background: u32,
    pub background_secondary: u32,
    pub text: u32,
    pub text_secondary: u32,
    pub card: u32,
}

/// Colors a card is drawn with (everything except the background fill).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CardPalette {
    pub mode: ThemeMode,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
}

/// Background fill of a card.
///
/// `Linear.angle_deg`: `0` = left → right, `90` = top → bottom (screen coordinates, y down).
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum CardBackground {
    Solid { color: u32 },
    Linear { from: u32, to: u32, angle_deg: f32 },
}

/// What the user picked in the theme chips.
#[derive(Debug, Clone, PartialEq)]
pub enum CardTheme {
    /// Production share-card tokens (`LIGHT_COLORS` / `DARK_COLORS`).
    Classic { mode: ThemeMode },
    /// One of the 14 reading themes by id (unknown ids fall back to classic light).
    Reading { theme_id: String },
    /// Custom 2-stop gradient; text colors are derived from its luminance.
    CustomGradient { from: u32, to: u32, angle_deg: f32 },
}

/// Background + palette for a [`CardTheme`].
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ResolvedTheme {
    pub background: CardBackground,
    pub palette: CardPalette,
}

struct ThemeRow {
    id: &'static str,
    name: &'static str,
    mode: ThemeMode,
    background: u32,
    background_secondary: u32,
    text: u32,
    text_secondary: u32,
    card: u32,
}

const fn row(id: &'static str, name: &'static str, mode: ThemeMode, colors: [u32; 5]) -> ThemeRow {
    ThemeRow {
        id,
        name,
        mode,
        background: 0xFF00_0000 | colors[0],
        background_secondary: 0xFF00_0000 | colors[1],
        text: 0xFF00_0000 | colors[2],
        text_secondary: 0xFF00_0000 | colors[3],
        card: 0xFF00_0000 | colors[4],
    }
}

use ThemeMode::{Dark, Light};

/// Order: light/dark pairs as in the app's reading-theme picker.
const THEMES: [ThemeRow; 14] = [
    row(
        "default",
        "Cream",
        Light,
        [0xF4F3EC, 0xEDEBE3, 0x06151C, 0x052C39, 0xDCDEDA],
    ),
    row(
        "dark-default",
        "Navy",
        Dark,
        [0x050B10, 0x06151C, 0xFFFFFF, 0xB0B0B0, 0x050B10],
    ),
    row(
        "parchment",
        "Parchment",
        Light,
        [0xF5E6C8, 0xEDDCBA, 0x2C1810, 0x5A3A28, 0xE5D4B2],
    ),
    row(
        "dark-sepia",
        "Sepia",
        Dark,
        [0x140F0A, 0x1C1610, 0xD4C4A8, 0x8A7A60, 0x140F0A],
    ),
    row(
        "white",
        "White",
        Light,
        [0xFFFFFF, 0xF5F5F5, 0x1A1A1A, 0x666666, 0xEEEEEE],
    ),
    row(
        "oled",
        "Black",
        Dark,
        [0x000000, 0x0A0A0A, 0xE8E8E8, 0x808080, 0x000000],
    ),
    row(
        "sage",
        "Sage",
        Light,
        [0xE8EBE4, 0xDFE3DB, 0x1C2B1E, 0x4A5C4E, 0xD5D9D0],
    ),
    row(
        "dark-sage",
        "Dark Sage",
        Dark,
        [0x141A16, 0x1A221C, 0xC0CCC2, 0x6E7E70, 0x141A16],
    ),
    row(
        "rose",
        "Rose",
        Light,
        [0xF5ECE8, 0xEDE2DD, 0x241A18, 0x6B4F47, 0xE3D8D3],
    ),
    row(
        "charcoal",
        "Charcoal",
        Dark,
        [0x1A1A1A, 0x222222, 0xE0E0E0, 0x888888, 0x1A1A1A],
    ),
    row(
        "cool",
        "Cool",
        Light,
        [0xEEF0F2, 0xE4E7EA, 0x1A1D21, 0x5A5F66, 0xD9DCE0],
    ),
    row(
        "indigo",
        "Indigo",
        Dark,
        [0x0E0C18, 0x141120, 0xD8D4E8, 0x7A74A0, 0x0E0C18],
    ),
    row(
        "sand",
        "Sand",
        Light,
        [0xF0D59A, 0xE8C888, 0x1A0800, 0x5C3418, 0xE0C07A],
    ),
    row(
        "dark-amber",
        "Amber",
        Dark,
        [0x150E04, 0x1E1508, 0xE8D4A8, 0x8A6E48, 0x150E04],
    ),
];

/// Production light card tokens (`LIGHT_COLORS`).
pub const CLASSIC_LIGHT_BACKGROUND: u32 = 0xFFF4_F3EC;
/// Production dark card tokens (`DARK_COLORS`).
pub const CLASSIC_DARK_BACKGROUND: u32 = 0xFF05_0B10;

const CLASSIC_LIGHT: CardPalette = CardPalette {
    mode: Light,
    text: 0xFF06_151C,
    secondary: 0xFF05_2C39,
    divider: 0xFF05_2C39,
};

const CLASSIC_DARK: CardPalette = CardPalette {
    mode: Dark,
    text: 0xFFE8_E8E8,
    secondary: 0xFFB0_B0B0,
    divider: 0xFFB0_B0B0,
};

fn to_public(r: &ThemeRow) -> ReadingTheme {
    ReadingTheme {
        id: r.id.to_owned(),
        name: r.name.to_owned(),
        mode: r.mode,
        background: r.background,
        background_secondary: r.background_secondary,
        text: r.text,
        text_secondary: r.text_secondary,
        card: r.card,
    }
}

fn find_row(id: &str) -> Option<&'static ThemeRow> {
    THEMES.iter().find(|t| t.id == id)
}

/// All 14 reading themes in picker order.
pub fn reading_themes() -> Vec<ReadingTheme> {
    THEMES.iter().map(to_public).collect()
}

/// Looks a reading theme up by id (`"default"`, `"dark-sepia"`, ...).
pub fn reading_theme(id: String) -> Option<ReadingTheme> {
    find_row(&id).map(to_public)
}

/// Production card palette for a light/dark mode.
pub fn card_palette(mode: ThemeMode) -> CardPalette {
    match mode {
        Light => CLASSIC_LIGHT,
        Dark => CLASSIC_DARK,
    }
}

fn channel(c: u32) -> f32 {
    let v = (c & 0xFF) as f32 / 255.0;
    if v <= 0.039_28 {
        v / 12.92
    } else {
        ((v + 0.055) / 1.055).powf(2.4)
    }
}

/// WCAG relative luminance (0 black .. 1 white) of an `0xAARRGGBB` color (alpha ignored).
pub fn color_luminance(argb: u32) -> f32 {
    0.2126 * channel(argb >> 16) + 0.7152 * channel(argb >> 8) + 0.0722 * channel(argb)
}

/// Luminance above which dark text has better contrast than light text.
pub const LIGHT_BACKGROUND_LUMINANCE: f32 = 0.18;

/// Palette that reads well on a 2-stop gradient (mean luminance decides light/dark text).
pub fn palette_for_gradient(from: u32, to: u32) -> CardPalette {
    let mean = (color_luminance(from) + color_luminance(to)) * 0.5;
    if mean > LIGHT_BACKGROUND_LUMINANCE {
        CLASSIC_LIGHT
    } else {
        CLASSIC_DARK
    }
}

/// Resolves the user's theme choice to a concrete background + palette.
pub fn resolve_theme(theme: CardTheme) -> ResolvedTheme {
    resolve_theme_ref(&theme)
}

pub(crate) fn resolve_theme_ref(theme: &CardTheme) -> ResolvedTheme {
    match theme {
        CardTheme::Classic { mode } => ResolvedTheme {
            background: CardBackground::Solid {
                color: match mode {
                    Light => CLASSIC_LIGHT_BACKGROUND,
                    Dark => CLASSIC_DARK_BACKGROUND,
                },
            },
            palette: card_palette(*mode),
        },
        CardTheme::Reading { theme_id } => match find_row(theme_id) {
            Some(t) => ResolvedTheme {
                background: CardBackground::Solid {
                    color: t.background,
                },
                palette: CardPalette {
                    mode: t.mode,
                    text: t.text,
                    secondary: t.text_secondary,
                    divider: t.text_secondary,
                },
            },
            None => resolve_theme_ref(&CardTheme::Classic { mode: Light }),
        },
        CardTheme::CustomGradient {
            from,
            to,
            angle_deg,
        } => {
            let from = 0xFF00_0000 | from;
            let to = 0xFF00_0000 | to;
            ResolvedTheme {
                background: CardBackground::Linear {
                    from,
                    to,
                    angle_deg: if angle_deg.is_finite() {
                        *angle_deg
                    } else {
                        0.0
                    },
                },
                palette: palette_for_gradient(from, to),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fourteen_unique_themes_seven_pairs() {
        let all = reading_themes();
        assert_eq!(all.len(), 14);
        let mut ids: Vec<&str> = all.iter().map(|t| t.id.as_str()).collect();
        ids.sort_unstable();
        ids.dedup();
        assert_eq!(ids.len(), 14);
        assert_eq!(all.iter().filter(|t| t.mode == Light).count(), 7);
        for pair in all.chunks(2) {
            assert_eq!(pair[0].mode, Light);
            assert_eq!(pair[1].mode, Dark);
        }
    }

    #[test]
    fn spec_values_exact() {
        let cream = reading_theme("default".into()).expect("cream");
        assert_eq!(cream.background, 0xFFF4F3EC);
        assert_eq!(cream.background_secondary, 0xFFEDEBE3);
        assert_eq!(cream.text, 0xFF06151C);
        assert_eq!(cream.text_secondary, 0xFF052C39);
        assert_eq!(cream.card, 0xFFDCDEDA);
        let amber = reading_theme("dark-amber".into()).expect("amber");
        assert_eq!(amber.background, 0xFF150E04);
        assert_eq!(amber.text, 0xFFE8D4A8);
        assert_eq!(amber.text_secondary, 0xFF8A6E48);
        let sand = reading_theme("sand".into()).expect("sand");
        assert_eq!(sand.background, 0xFFF0D59A);
        assert_eq!(sand.card, 0xFFE0C07A);
        let oled = reading_theme("oled".into()).expect("oled");
        assert_eq!(oled.background, 0xFF000000);
        assert!(reading_theme("nope".into()).is_none());
    }

    #[test]
    fn classic_tokens_match_production() {
        let l = card_palette(Light);
        assert_eq!(
            (l.text, l.secondary, l.divider),
            (0xFF06151C, 0xFF052C39, 0xFF052C39)
        );
        let d = card_palette(Dark);
        assert_eq!(
            (d.text, d.secondary, d.divider),
            (0xFFE8E8E8, 0xFFB0B0B0, 0xFFB0B0B0)
        );
        assert_eq!(
            resolve_theme(CardTheme::Classic { mode: Dark }).background,
            CardBackground::Solid { color: 0xFF050B10 }
        );
    }

    #[test]
    fn reading_theme_uses_text_secondary() {
        let r = resolve_theme(CardTheme::Reading {
            theme_id: "dark-sepia".into(),
        });
        assert_eq!(r.palette.mode, Dark);
        assert_eq!(r.palette.text, 0xFFD4C4A8);
        assert_eq!(r.palette.secondary, 0xFF8A7A60);
    }

    #[test]
    fn unknown_theme_falls_back_to_classic_light() {
        let r = resolve_theme(CardTheme::Reading {
            theme_id: "bogus".into(),
        });
        assert_eq!(r.palette, card_palette(Light));
    }

    #[test]
    fn gradient_text_follows_luminance() {
        let light = resolve_theme(CardTheme::CustomGradient {
            from: 0xF5E6C8,
            to: 0xFFFFFF,
            angle_deg: 90.0,
        });
        assert_eq!(light.palette.mode, Light);
        let dark = resolve_theme(CardTheme::CustomGradient {
            from: 0xFF1A1030,
            to: 0xFF0E3B43,
            angle_deg: f32::NAN,
        });
        assert_eq!(dark.palette.mode, Dark);
        match dark.background {
            CardBackground::Linear {
                from, angle_deg, ..
            } => {
                assert_eq!(from >> 24, 0xFF);
                assert_eq!(angle_deg, 0.0);
            }
            CardBackground::Solid { .. } => panic!("expected gradient"),
        }
    }

    #[test]
    fn luminance_extremes() {
        assert!(color_luminance(0xFF000000) < 0.001);
        assert!(color_luminance(0xFFFFFFFF) > 0.99);
    }
}
