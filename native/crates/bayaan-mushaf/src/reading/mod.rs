//! Verse-by-Verse reading mode data projection, word-level audio karaoke
//! highlight mapping, and linguistically weighted auto-scroll line cadence.
//!
//! Projects Mushaf page layouts (or full multi-page Surahs) into ordered
//! Surah-header and Verse records enriched with Tajweed spans, Allah-name spans,
//! Digital Khatt <-> QUL word positions, Sajdah metadata, localized Ayah
//! medallions, and O(log n) audio highlight lookup.

mod auto_scroll;
mod projection;
#[cfg(test)]
mod tests;
mod types;
mod verse_rows;

pub use auto_scroll::{
    AutoScrollConfig, AutoScrollLineCue, AutoScrollPlan, AutoScrollPreset, AutoScrollSample,
};
pub use projection::{
    project_page_verses, project_page_verses_with_basmala, project_page_verses_with_units,
    project_surah_verses, project_surah_verses_with_basmala, project_surah_verses_with_units,
};
pub use types::{
    ActiveAudioHighlight, AudioWordCue, ReadingEntry, ReadingPageProjection,
    ReadingSurahProjection, ReadingTranslationPart, ReadingVerse, ReadingWord,
    UNNUMBERED_BASMALA_ROW_KEY, WordAudioTiming,
};
use verse_rows::*;
