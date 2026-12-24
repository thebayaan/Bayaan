//! Surah, Juz, Hizb, Rub' and page lookups.

use super::surah_table::SURAH_ENTRIES;
use super::{PageBounds, SurahEntry};
use crate::page_bounds::MADANI_PAGE_BOUNDS;
use crate::rewayah::{
    HIZB_ANCHORS, JUZ_ANCHORS, RUB_ANCHORS, TOTAL_JUZ, anchor_index_for_verse, juz_anchor,
};
use bayaan_models::{BayaanError, BayaanResult, MushafScript, SurahMeta, TOTAL_SURAHS, VerseKey};
use std::sync::LazyLock;

/// Lazily materialized 114-surah [`SurahMeta`] catalog (derefs to `[SurahMeta; 114]` / `&[SurahMeta]`).
pub static SURAH_CATALOG: LazyLock<[SurahMeta; 114]> =
    LazyLock::new(|| std::array::from_fn(|i| SURAH_ENTRIES[i].to_surah_meta()));

/// Returns a slice of all 114 [`SurahMeta`] records in canonical order (`1..=114`).
pub fn all_surahs() -> &'static [SurahMeta] {
    &*SURAH_CATALOG
}

/// Returns the [`SurahMeta`] for 1-based surah `number` (`1..=114`) in O(1) time.
pub fn surah(number: u16) -> BayaanResult<&'static SurahMeta> {
    if !(1..=TOTAL_SURAHS).contains(&number) {
        return Err(BayaanError::InvalidSurah { surah: number });
    }
    SURAH_CATALOG
        .get(usize::from(number - 1))
        .ok_or(BayaanError::InvalidSurah { surah: number })
}

/// Returns the zero-allocation [`SurahEntry`] for 1-based surah `number` (`1..=114`) in O(1) time.
pub fn surah_entry(number: u16) -> BayaanResult<&'static SurahEntry> {
    if !(1..=TOTAL_SURAHS).contains(&number) {
        return Err(BayaanError::InvalidSurah { surah: number });
    }
    SURAH_ENTRIES
        .get(usize::from(number - 1))
        .ok_or(BayaanError::InvalidSurah { surah: number })
}

/// Returns the Juz (`1..=30`) in which ayah 1 of `surah_number` begins.
pub fn juz_start_for_surah(surah_number: u16) -> BayaanResult<u8> {
    Ok(surah_entry(surah_number)?.juz_start)
}

/// Returns all surahs that have at least one verse inside `juz` (`1..=30`), in
/// ascending surah order.
///
/// For Juz that fall entirely inside a long surah (e.g. Juz 2 inside Al-Baqarah,
/// Juz 5 inside An-Nisa), that surah is returned so every Juz `1..=30` is non-empty.
pub fn surahs_in_juz(juz: u8) -> BayaanResult<Vec<&'static SurahMeta>> {
    let start_verse = juz_anchor(juz)?.verse;
    let end_surah = if juz < TOTAL_JUZ {
        let next_start = juz_anchor(juz + 1)?.verse;
        if next_start.ayah == 1 {
            next_start.surah.saturating_sub(1)
        } else {
            next_start.surah
        }
    } else {
        TOTAL_SURAHS
    };

    let mut result = Vec::new();
    for id in start_verse.surah..=end_surah {
        result.push(surah(id)?);
    }
    Ok(result)
}

/// Validates `key` and returns the Juz (`1..=30`) containing it.
pub fn juz_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&JUZ_ANCHORS, key))
}

/// Validates `key` and returns the Hizb (`1..=60`) containing it.
pub fn hizb_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&HIZB_ANCHORS, key))
}

/// Validates `key` and returns the Rub' al-Hizb (`1..=240`) containing it.
pub fn rub_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&RUB_ANCHORS, key))
}

/// Returns the verified verse boundaries for `page` under `script` (strictly `1..=604`).
pub fn page_bounds(script: MushafScript, page: u16) -> BayaanResult<PageBounds> {
    script.validate_page(page)?;
    let table: &[(u16, u16, u16, u16)] = &MADANI_PAGE_BOUNDS;
    let max_page = script.total_pages();
    let &(first_surah, first_ayah, last_surah, last_ayah) = table
        .get(usize::from(page - 1))
        .ok_or(BayaanError::InvalidPage { page, max_page })?;

    let first_verse = VerseKey {
        surah: first_surah,
        ayah: first_ayah,
    };
    let last_verse = VerseKey {
        surah: last_surah,
        ayah: last_ayah,
    };
    let juz = anchor_index_for_verse(&JUZ_ANCHORS, first_verse);

    Ok(PageBounds {
        script,
        page,
        total_pages: max_page,
        first_verse,
        last_verse,
        juz,
    })
}

/// Returns the 1-based page number on which `key` first appears in `script`.
pub fn page_for_verse(_script: MushafScript, key: VerseKey) -> BayaanResult<u16> {
    key.validate()?;
    let table: &[(u16, u16, u16, u16)] = &MADANI_PAGE_BOUNDS;

    let idx = table.partition_point(|&(_, _, last_s, last_a)| {
        VerseKey {
            surah: last_s,
            ayah: last_a,
        } < key
    });
    let clamped = idx.min(table.len().saturating_sub(1));
    Ok((clamped as u16) + 1)
}
