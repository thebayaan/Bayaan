//! Surah lists and juz headers.

use bayaan_quran::{BuiltSurahList, JuzHeaderSection, SurahListRow};

use super::clamp_u32;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiJuzHeaderSection {
    pub juz: u8,
    pub start_page: u16,
    pub label_en: String,
    pub label_ar: String,
    pub surah_ids: Vec<u16>,
}

impl From<JuzHeaderSection> for FfiJuzHeaderSection {
    fn from(s: JuzHeaderSection) -> Self {
        Self {
            juz: s.juz,
            start_page: s.start_page,
            label_en: s.label_en,
            label_ar: s.label_ar,
            surah_ids: s.surah_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahRowCell {
    pub surah_id: u16,
    pub juz_start: Option<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSurahListRow {
    JuzHeader {
        juz: u8,
        start_page: u16,
        label_en: String,
        label_ar: String,
        key: String,
    },
    SurahRow {
        surah_ids: Vec<u16>,
        cells: Vec<FfiSurahRowCell>,
        has_juz_starts: bool,
        key: String,
    },
}

impl From<SurahListRow> for FfiSurahListRow {
    fn from(row: SurahListRow) -> Self {
        match row {
            SurahListRow::JuzHeader {
                juz,
                start_page,
                label_en,
                label_ar,
                key,
            } => Self::JuzHeader {
                juz,
                start_page,
                label_en,
                label_ar,
                key,
            },
            SurahListRow::SurahRow {
                surah_ids,
                juz_starts,
                key,
            } => {
                let has_juz_starts = juz_starts.is_some();
                let cells = surah_ids
                    .iter()
                    .enumerate()
                    .map(|(i, &surah_id)| FfiSurahRowCell {
                        surah_id,
                        juz_start: juz_starts
                            .as_ref()
                            .and_then(|v| v.get(i).copied().flatten()),
                    })
                    .collect();
                Self::SurahRow {
                    surah_ids,
                    cells,
                    has_juz_starts,
                    key,
                }
            }
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBuiltSurahList {
    pub items: Vec<FfiSurahListRow>,
    pub sticky_indices: Vec<u32>,
}

impl From<BuiltSurahList> for FfiBuiltSurahList {
    fn from(b: BuiltSurahList) -> Self {
        Self {
            items: b.items.into_iter().map(Into::into).collect(),
            sticky_indices: b.sticky_indices.into_iter().map(clamp_u32).collect(),
        }
    }
}
