//! Verified 114-surah metadata catalog, Juz lookups, and Mushaf page bounds.
//!
//! Every field of [`SURAH_ENTRIES`] and [`SURAH_CATALOG`] matches Bayaan's
//! `assets-linked/catalogs/surahData.json` verbatim (114 surahs, 6,236 verses).

use bayaan_models::{MushafScript, RevelationPlace, SurahMeta, VerseKey};
use serde::{Deserialize, Serialize};

mod lookup;
mod surah_list;
mod surah_table;

pub use lookup::{
    SURAH_CATALOG, all_surahs, hizb_for_verse, juz_for_verse, juz_start_for_surah, page_bounds,
    page_for_verse, rub_for_verse, surah, surah_entry, surahs_in_juz,
};
pub use surah_list::{
    BuiltSurahList, JuzHeaderSection, SurahListRow, SurahSortMode, all_30_juz_sections,
    all_juz_start_pages, build_surah_list_items, juz_display_name, juz_start_page, sort_surah_ids,
    sorted_surah_entries, sorted_surah_ids, surah_juz_sections,
};
pub use surah_table::SURAH_ENTRIES;

/// Zero-allocation static record for one of the 114 surahs, including its
/// starting Juz (`1..=30`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SurahEntry {
    pub id: u16,
    pub name: &'static str,
    pub name_arabic: &'static str,
    pub translated_name_english: &'static str,
    pub revelation_place: RevelationPlace,
    pub revelation_order: u16,
    pub bismillah_pre: bool,
    pub verses_count: u16,
    pub start_page: u16,
    pub end_page: u16,
    /// Juz (`1..=30`) in which ayah 1 of this surah begins.
    pub juz_start: u8,
}

impl SurahEntry {
    /// Converts this static entry into the UniFFI-exportable [`SurahMeta`] record.
    pub fn to_surah_meta(&self) -> SurahMeta {
        SurahMeta {
            id: self.id,
            name: self.name.to_owned(),
            name_arabic: self.name_arabic.to_owned(),
            translated_name_english: self.translated_name_english.to_owned(),
            revelation_place: self.revelation_place,
            revelation_order: self.revelation_order,
            bismillah_pre: self.bismillah_pre,
            verses_count: self.verses_count,
            start_page: self.start_page,
            end_page: self.end_page,
        }
    }
}

/// Verified verse boundaries for a single Mushaf page under a given [`MushafScript`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct PageBounds {
    pub script: MushafScript,
    pub page: u16,
    pub total_pages: u16,
    pub first_verse: VerseKey,
    pub last_verse: VerseKey,
    /// Juz (`1..=30`) that this page names in its header: the last one that begins on it or before
    /// it (`getJuzForPage`).
    pub juz: u8,
}
