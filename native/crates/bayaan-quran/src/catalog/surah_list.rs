//! Surah sort orders, Juz headers and the surah list builder.

use super::SurahEntry;
use super::lookup::{juz_start_for_surah, surahs_in_juz};
use super::surah_table::SURAH_ENTRIES;
use crate::rewayah::{JUZ_START_PAGES, TOTAL_JUZ};
use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

// ── 3-Way Surah Sorting, 30-Juz Headers & List Builder (`SurahsView`) ───────

/// 3-way Surah sort order matching `origin/develop` `components/SurahsView.tsx`
/// (`'asc' | 'desc' | 'revelation'`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum SurahSortMode {
    /// Mushaf order ascending (`1..=114`) with Juz headers in list view.
    #[default]
    Asc,
    /// Mushaf order descending (`114..=1`) with Juz headers in list view.
    Desc,
    /// Chronological revelation order (`revelation_order` ascending; no Juz headers).
    Revelation,
}

impl SurahSortMode {
    /// Returns `true` when list view renders Juz section headers for this sort mode
    /// (`asc` and `desc`, never `revelation`).
    pub const fn shows_juz_headers(self) -> bool {
        matches!(self, Self::Asc | Self::Desc)
    }
}

/// Juz section header grouping surahs along a sort order or for all 30 Juz.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct JuzHeaderSection {
    /// 1-based Juz number (`1..=30`).
    pub juz: u8,
    /// First Madani Mushaf page (`1..=604`) of this Juz (`JUZ_START_PAGES`).
    pub start_page: u16,
    /// English display label (`"Juz 'Amma"` for Juz 30, `"Juz {n}"` for 1..=29).
    pub label_en: String,
    /// Arabic display label (`"جزء عمّ"` for Juz 30, `"الجزء {n}"` for 1..=29).
    pub label_ar: String,
    /// Ordered 1-based surah IDs belonging to this section.
    pub surah_ids: Vec<u16>,
}

/// Row emitted by [`build_surah_list_items`], mirroring `utils/surahListItems.ts`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum SurahListRow {
    /// Sticky 1-column Juz section header.
    JuzHeader {
        juz: u8,
        start_page: u16,
        label_en: String,
        label_ar: String,
        key: String,
    },
    /// One row of `1..=num_columns` surahs (card or list mode).
    ///
    /// In multi-column list mode (`num_columns > 1` with `juz_headers = true`),
    /// `juz_starts` carries `Some(juz)` for each surah that opens a new Juz and
    /// `None` for sibling surahs in the same Juz; otherwise `juz_starts` is `None`.
    SurahRow {
        surah_ids: Vec<u16>,
        juz_starts: Option<Vec<Option<u8>>>,
        key: String,
    },
}

/// Complete flattened list + sticky header indices returned by [`build_surah_list_items`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BuiltSurahList {
    pub items: Vec<SurahListRow>,
    pub sticky_indices: Vec<usize>,
}

/// Returns all 30 Juz start pages (`1..=30`) in the 604-page Madani Mushaf.
pub const fn all_juz_start_pages() -> &'static [u16; 30] {
    &JUZ_START_PAGES
}

/// Returns the 1-based starting Madani Mushaf page for `juz` (`1..=30`).
pub fn juz_start_page(juz: u8) -> BayaanResult<u16> {
    if !(1..=TOTAL_JUZ).contains(&juz) {
        return Err(BayaanError::InvalidArgument {
            message: format!("juz out of range: {juz} (expected 1..={TOTAL_JUZ})"),
        });
    }
    JUZ_START_PAGES
        .get(usize::from(juz - 1))
        .copied()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("juz out of range: {juz}"),
        })
}

/// Returns the canonical display label for `juz` (`1..=30`), matching `data/juzData.ts`:
/// Juz 30 uses `"Juz 'Amma"` (EN) / `"جزء عمّ"` (AR), and Arabic numbers use Arabic-Indic digits.
pub fn juz_display_name(juz: u8, arabic: bool) -> String {
    if juz == 30 {
        if arabic {
            "جزء عمّ".to_owned()
        } else {
            "Juz 'Amma".to_owned()
        }
    } else if arabic {
        let digits: String = juz
            .to_string()
            .bytes()
            .filter_map(|b| char::from_u32(0x0660 + u32::from(b - b'0')))
            .collect();
        format!("الجزء {digits}")
    } else {
        format!("Juz {juz}")
    }
}

/// Returns all 114 static [`SurahEntry`] records ordered by `mode` (`Asc`, `Desc`, `Revelation`).
pub fn sorted_surah_entries(mode: SurahSortMode) -> Vec<&'static SurahEntry> {
    let mut entries: Vec<&'static SurahEntry> = SURAH_ENTRIES.iter().collect();
    match mode {
        SurahSortMode::Asc => {}
        SurahSortMode::Desc => entries.reverse(),
        SurahSortMode::Revelation => {
            entries.sort_by_key(|e| (e.revelation_order, e.id));
        }
    }
    entries
}

/// Returns all 114 surah IDs ordered by `mode` (`Asc`, `Desc`, `Revelation`).
pub fn sorted_surah_ids(mode: SurahSortMode) -> Vec<u16> {
    sorted_surah_entries(mode)
        .into_iter()
        .map(|e| e.id)
        .collect()
}

/// Sorts an arbitrary subset of surah IDs (`1..=114`) according to `mode`:
/// - [`SurahSortMode::Asc`]: ascending by surah number
/// - [`SurahSortMode::Desc`]: descending by surah number
/// - [`SurahSortMode::Revelation`]: ascending by chronological `revelation_order` (tie-broken by `id`)
pub fn sort_surah_ids(surah_ids: &[u16], mode: SurahSortMode) -> Vec<u16> {
    let mut ids = surah_ids.to_vec();
    match mode {
        SurahSortMode::Asc => ids.sort_unstable(),
        SurahSortMode::Desc => ids.sort_unstable_by(|a, b| b.cmp(a)),
        SurahSortMode::Revelation => ids.sort_unstable_by_key(|&id| {
            let rev = id
                .checked_sub(1)
                .and_then(|idx| SURAH_ENTRIES.get(usize::from(idx)))
                .map_or(u16::MAX, |e| e.revelation_order);
            (rev, id)
        }),
    }
    ids
}

/// Groups the 114 surahs into contiguous Juz header sections for `mode`:
/// - `Asc` / `Desc`: 28 distinct Juz header sections matching `SURAH_TO_JUZ` transitions
///   (Juz 2 and Juz 5 begin mid-surah inside Al-Baqarah and An-Nisa respectively).
/// - `Revelation`: returns empty (revelation order does not group by Juz).
pub fn surah_juz_sections(mode: SurahSortMode) -> Vec<JuzHeaderSection> {
    if !mode.shows_juz_headers() {
        return Vec::new();
    }
    let ordered = sorted_surah_entries(mode);
    let mut sections: Vec<JuzHeaderSection> = Vec::with_capacity(28);
    for entry in ordered {
        let juz = entry.juz_start;
        let same_as_prev = sections.last().is_some_and(|s| s.juz == juz);
        if same_as_prev {
            if let Some(last) = sections.last_mut() {
                last.surah_ids.push(entry.id);
            }
        } else {
            let start_page = JUZ_START_PAGES
                .get(usize::from(juz.saturating_sub(1)))
                .copied()
                .unwrap_or(1);
            sections.push(JuzHeaderSection {
                juz,
                start_page,
                label_en: juz_display_name(juz, false),
                label_ar: juz_display_name(juz, true),
                surah_ids: vec![entry.id],
            });
        }
    }
    sections
}

/// Returns all 30 Juz sections (`1..=30`) with exact start pages (`JUZ_START_PAGES`),
/// display labels, and all surahs containing at least one verse in each Juz.
pub fn all_30_juz_sections() -> Vec<JuzHeaderSection> {
    let mut out = Vec::with_capacity(usize::from(TOTAL_JUZ));
    for juz in 1..=TOTAL_JUZ {
        let start_page = JUZ_START_PAGES
            .get(usize::from(juz - 1))
            .copied()
            .unwrap_or(1);
        let surah_ids = surahs_in_juz(juz)
            .map(|list| list.into_iter().map(|s| s.id).collect())
            .unwrap_or_default();
        out.push(JuzHeaderSection {
            juz,
            start_page,
            label_en: juz_display_name(juz, false),
            label_ar: juz_display_name(juz, true),
            surah_ids,
        });
    }
    out
}

/// Builds rows and sticky Juz header indices mirroring `utils/surahListItems.ts`
/// (`buildSurahListItems`) verbatim for both 1-column phone lists and multi-column iPad layouts.
pub fn build_surah_list_items(
    surah_ids: &[u16],
    is_list_view: bool,
    num_columns: usize,
    juz_headers: bool,
) -> BuiltSurahList {
    let cols = num_columns.max(1);
    let key_prefix = if is_list_view { "surah" } else { "card" };
    let mut items = Vec::new();
    let mut sticky_indices = Vec::new();

    let push_rows = |section: &[u16], out: &mut Vec<SurahListRow>| {
        for chunk in section.chunks(cols) {
            let joined = chunk
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join("-");
            out.push(SurahListRow::SurahRow {
                surah_ids: chunk.to_vec(),
                juz_starts: None,
                key: format!("{key_prefix}-{joined}"),
            });
        }
    };

    if !is_list_view || !juz_headers {
        push_rows(surah_ids, &mut items);
        return BuiltSurahList {
            items,
            sticky_indices,
        };
    }

    if cols > 1 {
        let mut prev_juz: Option<u8> = None;
        let starts: Vec<Option<u8>> = surah_ids
            .iter()
            .map(|&id| {
                let juz = juz_start_for_surah(id).unwrap_or(1);
                let is_start = prev_juz != Some(juz);
                prev_juz = Some(juz);
                if is_start { Some(juz) } else { None }
            })
            .collect();

        for (chunk, start_chunk) in surah_ids.chunks(cols).zip(starts.chunks(cols)) {
            let joined = chunk
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join("-");
            let juz_starts = if start_chunk.iter().any(Option::is_some) {
                Some(start_chunk.to_vec())
            } else {
                None
            };
            items.push(SurahListRow::SurahRow {
                surah_ids: chunk.to_vec(),
                juz_starts,
                key: format!("{key_prefix}-{joined}"),
            });
        }
        return BuiltSurahList {
            items,
            sticky_indices,
        };
    }

    let mut section: Vec<u16> = Vec::new();
    let mut current_juz: Option<u8> = None;
    for &id in surah_ids {
        let juz = juz_start_for_surah(id).unwrap_or(1);
        if current_juz != Some(juz) {
            push_rows(&section, &mut items);
            section.clear();
            current_juz = Some(juz);
            sticky_indices.push(items.len());
            let start_page = JUZ_START_PAGES
                .get(usize::from(juz.saturating_sub(1)))
                .copied()
                .unwrap_or(1);
            items.push(SurahListRow::JuzHeader {
                juz,
                start_page,
                label_en: juz_display_name(juz, false),
                label_ar: juz_display_name(juz, true),
                key: format!("juz-{juz}"),
            });
        }
        section.push(id);
    }
    push_rows(&section, &mut items);

    BuiltSurahList {
        items,
        sticky_indices,
    }
}
