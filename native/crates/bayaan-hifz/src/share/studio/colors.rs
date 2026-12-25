//! Card sizes, share constants, surah name glyphs and the two-theme palette.

use serde::{Deserialize, Serialize};

use crate::share::theme::{CLASSIC_DARK_BACKGROUND, CLASSIC_LIGHT_BACKGROUND, ThemeMode};

// ── Production Constants (`shareCardConstants.ts`) ──────────────────────────

pub const STUDIO_CARD_WIDTH: f32 = 1080.0;
pub const STUDIO_CARD_PADDING: f32 = 60.0;
pub const STUDIO_CARD_CONTENT_WIDTH: f32 = STUDIO_CARD_WIDTH - STUDIO_CARD_PADDING * 2.0;

pub const STUDIO_VERSE_FONT_SIZE: f32 = 48.0;
pub const STUDIO_WATERMARK_FONT_SIZE: f32 = 22.0;
pub const STUDIO_WATERMARK_ICON_SIZE: f32 = 28.0;
pub const STUDIO_WATERMARK_GAP: f32 = 8.0;
pub const STUDIO_VERSE_LINE_HEIGHT: f32 = 1.8;

pub const STUDIO_HEADER_NAME_RATIO: f32 = 0.4;

pub const STUDIO_TOP_PADDING: f32 = 50.0;
pub const STUDIO_HEADER_BOTTOM_GAP: f32 = 40.0;
pub const STUDIO_VERSE_BOTTOM_GAP: f32 = 30.0;
pub const STUDIO_BOTTOM_PADDING: f32 = 40.0;
pub const STUDIO_SURAH_GAP: f32 = 30.0;

pub const STUDIO_BASMALLAH_FONT_RATIO: f32 = 0.85;
pub const STUDIO_BASMALLAH_BOTTOM_GAP: f32 = 12.0;

/// DigitalKhatt reference font/space coordinates (`buildShareCardParagraphs.ts:48-49`).
pub const STUDIO_DK_FONT_UNIT: f32 = 1000.0;
pub const STUDIO_DK_SPACE_UNIT: f32 = 100.0;

/// Ornamental Surah divider glyph (`U+E000`) inside `quran-common.ttf`.
pub const STUDIO_DIVIDER_CHAR: char = '\u{E000}';

/// Canonical web share base URL (`config/branding.js::shareBaseUrl`).
pub const SHARE_BASE_URL: &str = "https://app.thebayaan.com";

/// Exact `QCF_FullSurah_HD_COLOR` codepoints for Surahs 1–114 inside `surah-name-qcf.ttf`
/// (verified 1:1 against `constants/surahNameGlyphs.ts` and `bayaan-mushaf::decorations`).
pub const STUDIO_QCF_SURAH_CODEPOINTS: [u32; 114] = [
    // Surahs 1–21: FC45–FC64
    0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51, 0xFC52, 0xFC53, 0xFC55, 0xFC56,
    0xFC58, 0xFC5A, 0xFC5B, 0xFC5C, 0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
    // Surahs 22–114: FB51–FBEB
    0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B, 0xFB5D, 0xFB5E, 0xFB60, 0xFB61,
    0xFB63, 0xFB64, 0xFB66, 0xFB67, 0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
    0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F, 0xFB81, 0xFB82, 0xFB84, 0xFB85,
    0xFB87, 0xFB88, 0xFB8A, 0xFB8B, 0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
    0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3, 0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9,
    0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF, 0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
    0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7, 0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD,
    0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3, 0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
];

/// Returns the `SurahNameQCF` glyph character for `surah_number` (`1..=114`).
pub fn studio_qcf_surah_char(surah_number: u16) -> Option<char> {
    let idx = usize::from(surah_number.checked_sub(1)?);
    let cp = *STUDIO_QCF_SURAH_CODEPOINTS.get(idx)?;
    char::from_u32(cp)
}

// ── 2-Theme Palette (`LIGHT_COLORS` / `DARK_COLORS`) ────────────────────────

/// Strictly 2-theme color tokens for Share Card Studio (`shareCardConstants.ts:30-49`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StudioCardColors {
    pub mode: ThemeMode,
    pub is_dark_mode: bool,
    pub background: u32,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
    pub background_hex: String,
    pub text_hex: String,
    pub secondary_hex: String,
    pub divider_hex: String,
}

/// Returns exact Light (`#f4f3ec`) or Dark (`#050b10`) Share Card Studio colors.
pub fn studio_card_colors(is_dark_mode: bool) -> StudioCardColors {
    if is_dark_mode {
        StudioCardColors {
            mode: ThemeMode::Dark,
            is_dark_mode: true,
            background: CLASSIC_DARK_BACKGROUND,
            text: 0xFFE8_E8E8,
            secondary: 0xFFB0_B0B0,
            divider: 0xFFB0_B0B0,
            background_hex: "#050b10".to_owned(),
            text_hex: "#e8e8e8".to_owned(),
            secondary_hex: "#B0B0B0".to_owned(),
            divider_hex: "#B0B0B0".to_owned(),
        }
    } else {
        StudioCardColors {
            mode: ThemeMode::Light,
            is_dark_mode: false,
            background: CLASSIC_LIGHT_BACKGROUND,
            text: 0xFF06_151C,
            secondary: 0xFF05_2C39,
            divider: 0xFF05_2C39,
            background_hex: "#f4f3ec".to_owned(),
            text_hex: "#06151C".to_owned(),
            secondary_hex: "#052c39".to_owned(),
            divider_hex: "#052c39".to_owned(),
        }
    }
}
