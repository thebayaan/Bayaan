//! Authoritative `origin/develop` Share Card Studio layout planner & app-wide URL/text sharing.
//!
//! Pure data in / pure data out (`#![forbid(unsafe_code)]`, `#![deny(clippy::unwrap_used)]`,
//! zero platform dependencies, Android & iOS portable).
//!
//! Implements 1:1 parity with `Bayaan/components/share/shareCardConstants.ts`,
//! `buildShareCardParagraphs.ts`, `ShareCardPreview.tsx`, `ShareContent.tsx`, and
//! `utils/shareUtils.ts`:
//! - Fixed `1080 px` export canvas width (`padding = 60`, `contentWidth = 960`), scalable to
//!   any visible preview width while preserving exact proportions (`scale = contentWidth / 960`).
//! - Dynamic vertical height (NO fixed aspect-ratio selector and NO shrinking verse auto-fit).
//! - Strictly 2 themes matching app `isDarkMode`:
//!   - Light: `#f4f3ec` background, `#06151C` text, `#052c39` secondary/divider
//!   - Dark: `#050b10` background, `#e8e8e8` text, `#B0B0B0` secondary/divider
//!   - Zero custom theme picker and zero backdrop starburst.
//! - Multi-surah sequential grouping (`group_verses_by_surah`) with `QuranCommon` (`U+E000`)
//!   ornamental divider + `SurahNameQCF` calligraphy glyph (`dividerFontSize * 0.4`, SrcIn recolor).
//! - Rewayah-aware Basmallah (excluded for Surahs 1 & 9, OpenType `basm = 1`, ratio `0.85`).
//! - DigitalKhatt verse marker deduplication (`U+06DD`) & ayah-adjacent space widening
//!   (`100 * (verseFontSize / 1000)`).
//! - Centered non-Hafs rewayah disclosure label directly above the centered starburst watermark.
//! - App-wide `https://app.thebayaan.com` URL builders and Share-as-Text citation formatters.

mod colors;
mod layout;
#[cfg(test)]
mod tests;
mod types;
mod urls;
mod verse_text;

pub use colors::*;
pub use layout::*;
pub use types::*;
pub use urls::*;
pub use verse_text::*;
