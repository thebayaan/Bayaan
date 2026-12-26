//! QCF page, line, word and placed-layout types.

use bayaan_models::VerseKey;
use serde::{Deserialize, Serialize};

/// OpenType font variant derived from a single downloaded `p{page}.ttf` v4 Tajweed font.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum QcfFontVariant {
    /// Original COLR/CPAL light Tajweed palette (unmodified bytes).
    V4,
    /// Monochrome outlines (renames `COLR` -> `COLX` and `CPAL` -> `CPAX`).
    V4Mono,
    /// Dark Tajweed palette (copies CPAL palette 1 into palette 0).
    V4Dark,
}

impl QcfFontVariant {
    pub fn parse(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "v4-mono" | "mono" => Self::V4Mono,
            "v4-dark" | "dark" => Self::V4Dark,
            _ => Self::V4,
        }
    }
}

/// Line classification on a QCF 1440 Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum QcfLineType {
    Ayah,
    SurahName,
    Basmallah,
}

/// Single word glyph entry on a QCF 1440 line.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfWord {
    pub id: u32,
    pub surah: u16,
    pub ayah: u16,
    pub position: u16,
    pub glyph: String,
    pub is_ayah_end: bool,
}

/// Single line on a QCF 1440 page.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfLine {
    pub line_number: u8,
    pub line_type: QcfLineType,
    pub is_centered: bool,
    pub surah_number: Option<u16>,
    pub words: Vec<QcfWord>,
}

/// Complete parsed QCF 1440 Mushaf page.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfPageModel {
    pub page_number: u16,
    pub lines: Vec<QcfLine>,
}

/// Computed layout geometry for one QCF line (`QCFPageLayout.ts` 1:1).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QcfPlacedLineMetrics {
    pub line_index: u32,
    pub line_number: u8,
    pub line_type: QcfLineType,
    pub is_centered: bool,
    pub surah_number: Option<u16>,
    pub y_top: f32,
    pub height: f32,
    pub baseline: f32,
    pub font_size: f32,
    /// Inter-word gap in points (`0.0` on centered/single-word lines, may be slightly negative up to `-2%` squeeze).
    pub gap: f32,
    pub word_xs: Vec<f32>,
    pub word_widths: Vec<f32>,
}

/// Complete cached QCF page layout snapshot (ready for O(1) rendering and O(1) hit-testing).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CachedQcfPageLayout {
    pub page_number: u16,
    pub font_size: f32,
    pub line_left: f32,
    pub line_width: f32,
    pub page: QcfPageModel,
    pub lines: Vec<QcfPlacedLineMetrics>,
}

/// Exact QCF word hit result returned by [`hit_test_qcf_placed_lines`] (`QCFPageLayout.ts::qcfWordAt` 1:1).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct QcfWordHit {
    pub line_index: u32,
    pub line_number: u8,
    pub word_index: u32,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub glyph: String,
    pub is_ayah_end: bool,
    pub x: f32,
    pub y_top: f32,
    pub width: f32,
    pub height: f32,
}
