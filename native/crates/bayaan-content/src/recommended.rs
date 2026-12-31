//! Smart 20-language Quran translation & tafseer recommendation engine AND
//! canonical Home 12-Shelf, Hero Cards, Situational Ordering, Continue Reading,
//! Recent Activity, and Pinned Items engine.
//!
//! - Verbatim Rust port of `thebayaan/Bayaan` PR #589 (`i18n/recommendedContent.ts`):
//!   - Arabic (`LanguageCode::Ar`) requires **no translation** (`translation_id: None`)
//!     and recommends Arabic **Tafsir Muyassar** (`"16"`).
//!   - English (`LanguageCode::En`) uses bundled `"clear-quran"` and bundled `"169"` (Ibn Kathir Abridged).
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

mod activity;
mod card_options;
mod feed;
mod hero;
mod language_content;
mod random;
mod shelves;
mod situational;

pub use activity::*;
pub use card_options::*;
pub use feed::*;
pub use hero::*;
pub use language_content::*;
pub use random::*;
pub use shelves::*;
pub use situational::*;
