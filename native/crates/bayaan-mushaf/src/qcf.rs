//! Pure-Rust QCF 1440 (King Fahd Complex v4) engine:
//! - Parses `qcf-pages.json` (604 pages, lines, glyphs, word metadata)
//! - In-memory OpenType sfnt binary font patcher (`COLR`/`CPAL` for `v4-mono` & `v4-dark`)
//!   with exact OpenType table checksum + `head.checkSumAdjustment` recomputation
//! - Deterministic `em`-based line layout (`QCFPageLayout.ts` 1:1 parity)
//!
//! Shared across iOS (CoreGraphics) and Android (Canvas/Skia) via UniFFI.

use std::collections::HashMap;
use std::fs;
use std::num::NonZeroUsize;
use std::path::Path;
use std::sync::Arc;

use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use lru::LruCache;
use serde::{Deserialize, Serialize};
use ttf_parser::Face as TtfFace;

/// Line width as a share of content width (matching DigitalKhatt's 400/17000 margins, `QCFPageLayout.ts:32`).
pub const QCF_LINE_WIDTH_RATIO: f32 = 1.0 - (2.0 * 400.0) / 17_000.0;

/// Median natural width of a full 1441H QCF line, in em (`QCFPageLayout.ts:35`).
pub const QCF_DEFAULT_LINE_EM: f32 = 16.09;

/// Lower bound for a page's own reference line width in em (`QCFPageLayout.ts:39`).
pub const QCF_MIN_LINE_EM: f32 = 15.5;

/// Upper bound for a page's own reference line width in em (`QCFPageLayout.ts:40`).
pub const QCF_MAX_LINE_EM: f32 = 16.8;

/// Full lines wider than `median * (1 + QCF_REFERENCE_TOLERANCE)` are excluded from the page reference (`QCFPageLayout.ts:47`).
pub const QCF_REFERENCE_TOLERANCE: f32 = 0.015;

/// Most a full QCF line is squeezed through its word gaps, as a share of line width (`QCFPageLayout.ts:50`).
pub const QCF_MAX_SQUEEZE: f32 = 0.02;

/// Typical QCF line ink above baseline in em (`QCFPageLayout.ts:53`).
pub const QCF_INK_ABOVE_EM: f32 = 1.19;

/// Typical QCF line ink below baseline in em (`QCFPageLayout.ts:54`).
pub const QCF_INK_BELOW_EM: f32 = 0.45;

/// Default bounded LRU capacity for cached QCF page layouts (matches the 24-typeface QCF LRU).
pub const QCF_LAYOUT_CACHE_CAPACITY: usize = 24;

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

/// Full QCF 1440 page index parsed from `qcf-pages.json`.
#[derive(Debug, Clone, Default)]
pub struct QcfPagesIndex {
    pages: HashMap<u16, QcfPageModel>,
}

#[derive(Deserialize)]
struct CompactQcfFile {
    pages: Vec<CompactQcfPage>,
}

#[derive(Deserialize)]
struct CompactQcfPage {
    p: u16,
    l: Vec<CompactQcfLine>,
}

#[derive(Deserialize)]
struct CompactQcfLine {
    n: u8,
    k: String,
    #[serde(default)]
    c: Option<u8>,
    #[serde(default)]
    s: Option<u16>,
    #[serde(default)]
    w: Option<Vec<(u32, String, String)>>,
}

#[derive(Deserialize)]
struct RawQcfRoot {
    pages: HashMap<String, Vec<RawQcfLine>>,
}

#[derive(Deserialize)]
struct RawQcfLine {
    #[serde(default, alias = "lineNumber")]
    line_number: Option<u8>,
    #[serde(default, alias = "lineType", alias = "type")]
    line_type: Option<String>,
    #[serde(default, alias = "isCentered")]
    is_centered: Option<bool>,
    #[serde(default, alias = "surahNumber")]
    surah_number: Option<u16>,
    #[serde(default)]
    words: Vec<RawQcfWord>,
}

#[derive(Deserialize)]
struct RawQcfWord {
    #[serde(default)]
    id: u32,
    #[serde(default)]
    surah: Option<u16>,
    #[serde(default)]
    ayah: Option<u16>,
    #[serde(default, alias = "verseKey")]
    verse_key: Option<String>,
    #[serde(default, alias = "word")]
    position: Option<u16>,
    #[serde(default, alias = "codeV2", alias = "code_v2", alias = "text")]
    glyph: Option<String>,
    #[serde(default, alias = "isAyahEnd")]
    is_ayah_end: Option<bool>,
    #[serde(default, alias = "charType")]
    char_type: Option<String>,
}

impl QcfPagesIndex {
    /// Parses `qcf-pages.json` directly from disk.
    pub fn from_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read qcf-pages.json: {e}"),
        })?;
        Self::from_json(&content)
    }

    /// Parses `qcf-pages.json` from a JSON string (supports Bayaan compact format v2
    /// `{"format": 2, "pages": [{"p": 1, "l": [...]}]}`, `{"pages": {"1": [...]}}`,
    /// and top-level `{"1": [...]}` shapes).
    pub fn from_json(json: &str) -> BayaanResult<Self> {
        if let Ok(mut compact) = serde_json::from_str::<CompactQcfFile>(json) {
            compact.pages.sort_by_key(|p| p.p);
            let mut ordered_pages: Vec<QcfPageModel> = Vec::with_capacity(compact.pages.len());
            for cp in compact.pages {
                let mut lines = Vec::with_capacity(cp.l.len());
                for cl in cp.l {
                    let lt = match cl.k.as_str() {
                        "s" | "surah_name" => QcfLineType::SurahName,
                        "b" | "basmallah" | "basmala" => QcfLineType::Basmallah,
                        _ => QcfLineType::Ayah,
                    };
                    let is_centered =
                        cl.c.unwrap_or(0) != 0 || lt != QcfLineType::Ayah || cp.p <= 2;
                    let mut words = Vec::new();
                    if let Some(raw_w) = cl.w {
                        words.reserve(raw_w.len());
                        for (id, loc, glyph) in raw_w {
                            if glyph.is_empty() {
                                continue;
                            }
                            let mut parts = loc.split(':');
                            let s = parts
                                .next()
                                .and_then(|v| v.parse::<u16>().ok())
                                .unwrap_or(1);
                            let a = parts
                                .next()
                                .and_then(|v| v.parse::<u16>().ok())
                                .unwrap_or(1);
                            let pos = parts
                                .next()
                                .and_then(|v| v.parse::<u16>().ok())
                                .unwrap_or(1);
                            words.push(QcfWord {
                                id,
                                surah: s,
                                ayah: a,
                                position: pos,
                                glyph,
                                is_ayah_end: false,
                            });
                        }
                    }
                    lines.push(QcfLine {
                        line_number: cl.n,
                        line_type: lt,
                        is_centered,
                        surah_number: cl.s,
                        words,
                    });
                }
                lines.sort_by_key(|l| l.line_number);
                ordered_pages.push(QcfPageModel {
                    page_number: cp.p,
                    lines,
                });
            }

            // Mark the final token of each `(surah, ayah)` across Quran reading order
            // as `is_ayah_end = true` (matching QCFDataService.ts:17 — every ayah's
            // last token in `qcf-pages.json` is its medallion glyph, 6,236 total).
            let mut ayah_end_coords: Vec<(usize, usize, usize)> = Vec::new();
            let mut last_seen: Option<(usize, usize, usize, u16, u16)> = None;
            for (p_idx, page) in ordered_pages.iter().enumerate() {
                for (l_idx, line) in page.lines.iter().enumerate() {
                    if line.line_type != QcfLineType::Ayah {
                        continue;
                    }
                    for (w_idx, word) in line.words.iter().enumerate() {
                        if let Some((pp, pl, pw, prev_s, prev_a)) = last_seen
                            && (prev_s != word.surah || prev_a != word.ayah)
                        {
                            ayah_end_coords.push((pp, pl, pw));
                        }
                        last_seen = Some((p_idx, l_idx, w_idx, word.surah, word.ayah));
                    }
                }
            }
            if let Some((pp, pl, pw, _, _)) = last_seen {
                ayah_end_coords.push((pp, pl, pw));
            }
            for (p_idx, l_idx, w_idx) in ayah_end_coords {
                if let Some(word) = ordered_pages
                    .get_mut(p_idx)
                    .and_then(|p| p.lines.get_mut(l_idx))
                    .and_then(|l| l.words.get_mut(w_idx))
                {
                    word.is_ayah_end = true;
                }
            }

            let mut pages = HashMap::with_capacity(ordered_pages.len());
            for page in ordered_pages {
                pages.insert(page.page_number, page);
            }
            return Ok(Self { pages });
        }

        let raw_pages: HashMap<String, Vec<RawQcfLine>> =
            if let Ok(root) = serde_json::from_str::<RawQcfRoot>(json) {
                root.pages
            } else {
                serde_json::from_str::<HashMap<String, Vec<RawQcfLine>>>(json).map_err(|e| {
                    BayaanError::DatabaseError {
                        message: format!("invalid qcf-pages.json: {e}"),
                    }
                })?
            };

        let mut pages = HashMap::with_capacity(raw_pages.len());
        for (page_str, raw_lines) in raw_pages {
            let Ok(page_num) = page_str.parse::<u16>() else {
                continue;
            };
            let mut lines = Vec::with_capacity(raw_lines.len());
            for (idx, rl) in raw_lines.into_iter().enumerate() {
                let line_number = rl.line_number.unwrap_or_else(|| (idx + 1) as u8);
                let lt = match rl.line_type.as_deref().unwrap_or("ayah") {
                    "surah_name" | "surahName" => QcfLineType::SurahName,
                    "basmallah" | "basmala" => QcfLineType::Basmallah,
                    _ => QcfLineType::Ayah,
                };
                let is_centered =
                    rl.is_centered.unwrap_or(false) || lt != QcfLineType::Ayah || page_num <= 2;

                let mut words = Vec::with_capacity(rl.words.len());
                for (w_idx, rw) in rl.words.into_iter().enumerate() {
                    let glyph = rw.glyph.unwrap_or_default();
                    if glyph.is_empty() {
                        continue;
                    }
                    let (mut s, mut a) = (rw.surah.unwrap_or(0), rw.ayah.unwrap_or(0));
                    if (s == 0 || a == 0)
                        && let Some(vk) = rw.verse_key.as_deref()
                    {
                        let mut parts = vk.split(':');
                        if let (Some(ps), Some(pa)) = (parts.next(), parts.next()) {
                            s = ps.parse().unwrap_or(s);
                            a = pa.parse().unwrap_or(a);
                        }
                    }
                    let pos = rw.position.unwrap_or_else(|| (w_idx + 1) as u16);
                    let is_end =
                        rw.is_ayah_end.unwrap_or(false) || rw.char_type.as_deref() == Some("end");
                    words.push(QcfWord {
                        id: rw.id,
                        surah: s,
                        ayah: a,
                        position: pos,
                        glyph,
                        is_ayah_end: is_end,
                    });
                }

                lines.push(QcfLine {
                    line_number,
                    line_type: lt,
                    is_centered,
                    surah_number: rl.surah_number,
                    words,
                });
            }
            lines.sort_by_key(|l| l.line_number);
            pages.insert(
                page_num,
                QcfPageModel {
                    page_number: page_num,
                    lines,
                },
            );
        }

        Ok(Self { pages })
    }

    pub fn page(&self, page_number: u16) -> Option<&QcfPageModel> {
        self.pages.get(&page_number)
    }

    pub fn line_count(&self, page_number: u16) -> u8 {
        self.pages
            .get(&page_number)
            .map(|p| p.lines.len() as u8)
            .unwrap_or(if page_number <= 2 { 8 } else { 15 })
    }

    pub fn page_count(&self) -> usize {
        self.pages.len()
    }
}

// ============================================================================
// Pure-Rust OpenType sfnt COLR/CPAL Binary Patcher
// ============================================================================

/// Patches raw QCF v4 TrueType font bytes for `v4-mono` (hide COLR/CPAL tables as
/// `COLX`/`CPAX`) or `v4-dark` (rewrite 2-byte `CPAL.colorRecordIndices[0]` to point at
/// palette 1, matching `QCFColorPalette.ts:108`), recomputing OpenType table checksums and
/// `head.checkSumAdjustment`.
pub fn patch_qcf_font_bytes(source: &[u8], variant: QcfFontVariant) -> Vec<u8> {
    if variant == QcfFontVariant::V4 || source.len() < 12 {
        return source.to_vec();
    }

    let mut data = source.to_vec();
    if read_u32_be(&data, 0) != 0x0001_0000 {
        return data;
    }
    let num_tables = read_u16_be(&data, 4) as usize;
    let Some(dir_end) = num_tables
        .checked_mul(16)
        .and_then(|n| 12usize.checked_add(n))
    else {
        return data;
    };
    if data.len() < dir_end {
        return data;
    }

    let mut head_offset: Option<usize> = None;
    let mut head_length: usize = 0;
    let mut modified = false;

    match variant {
        QcfFontVariant::V4 => return data,

        QcfFontVariant::V4Mono => {
            for i in 0..num_tables {
                let rec = 12 + i * 16;
                let tag = &data[rec..rec + 4];
                if tag == b"COLR" {
                    data[rec..rec + 4].copy_from_slice(b"COLX");
                    modified = true;
                } else if tag == b"CPAL" {
                    data[rec..rec + 4].copy_from_slice(b"CPAX");
                    modified = true;
                } else if tag == b"head" {
                    head_offset = Some(read_u32_be(&data, rec + 8) as usize);
                    head_length = read_u32_be(&data, rec + 12) as usize;
                }
            }
        }

        QcfFontVariant::V4Dark => {
            let mut cpal_rec: Option<usize> = None;
            for i in 0..num_tables {
                let rec = 12 + i * 16;
                let tag = &data[rec..rec + 4];
                if tag == b"CPAL" {
                    cpal_rec = Some(rec);
                } else if tag == b"head" {
                    head_offset = Some(read_u32_be(&data, rec + 8) as usize);
                    head_length = read_u32_be(&data, rec + 12) as usize;
                }
            }

            if let Some(rec) = cpal_rec {
                let tbl_off = read_u32_be(&data, rec + 8) as usize;
                let tbl_len = read_u32_be(&data, rec + 12) as usize;
                let tbl_end = tbl_off.checked_add(tbl_len);
                if tbl_len >= 16
                    && let Some(end) = tbl_end
                    && end <= data.len()
                {
                    let version = read_u16_be(&data, tbl_off);
                    let num_entries = read_u16_be(&data, tbl_off + 2) as usize;
                    let num_palettes = read_u16_be(&data, tbl_off + 4) as usize;
                    let num_color_records = read_u16_be(&data, tbl_off + 6) as usize;
                    let color_records_off = read_u32_be(&data, tbl_off + 8) as usize;

                    let header_end = num_palettes
                        .checked_mul(2)
                        .and_then(|n| 12usize.checked_add(n));
                    let colors_end = num_color_records
                        .checked_mul(4)
                        .and_then(|n| color_records_off.checked_add(n));

                    if version <= 1
                        && num_palettes > 1
                        && num_entries > 0
                        && let (Some(hdr_end), Some(col_end)) = (header_end, colors_end)
                        && hdr_end <= tbl_len
                        && color_records_off >= hdr_end
                        && col_end <= tbl_len
                    {
                        let p1_start = read_u16_be(&data, tbl_off + 14);
                        if (p1_start as usize)
                            .checked_add(num_entries)
                            .is_some_and(|needed| needed <= num_color_records)
                        {
                            // Rewrite only 2-byte `colorRecordIndices[0]` to point at palette 1
                            // (matching `QCFColorPalette.ts:108`).
                            write_u16_be(&mut data, tbl_off + 12, p1_start);
                            let cpal_csum = sfnt_checksum(&data, tbl_off, tbl_len);
                            write_u32_be(&mut data, rec + 4, cpal_csum);
                            modified = true;
                        }
                    }
                }
            }
        }
    }

    // Recompute `head.checkSumAdjustment` = 0xB1B0AFBA - whole_font_checksum
    if modified
        && let Some(h_off) = head_offset
        && head_length >= 12
        && h_off.checked_add(12).is_some_and(|end| end <= data.len())
    {
        write_u32_be(&mut data, h_off + 8, 0);
        let full_csum = sfnt_checksum(&data, 0, data.len());
        let adjustment = 0xB1B0_AFBAu32.wrapping_sub(full_csum);
        write_u32_be(&mut data, h_off + 8, adjustment);
    }

    data
}

fn read_u16_be(data: &[u8], off: usize) -> u16 {
    if off + 2 > data.len() {
        return 0;
    }
    u16::from_be_bytes([data[off], data[off + 1]])
}

fn read_u32_be(data: &[u8], off: usize) -> u32 {
    if off + 4 > data.len() {
        return 0;
    }
    u32::from_be_bytes([data[off], data[off + 1], data[off + 2], data[off + 3]])
}

fn write_u16_be(data: &mut [u8], off: usize, val: u16) {
    if off + 2 <= data.len() {
        data[off..off + 2].copy_from_slice(&val.to_be_bytes());
    }
}

fn write_u32_be(data: &mut [u8], off: usize, val: u32) {
    if off + 4 <= data.len() {
        data[off..off + 4].copy_from_slice(&val.to_be_bytes());
    }
}

fn sfnt_checksum(data: &[u8], offset: usize, length: usize) -> u32 {
    let end = offset.saturating_add(length).min(data.len());
    let mut sum: u32 = 0;
    let mut i = offset;
    while i < end {
        let b0 = u32::from(data[i]);
        let b1 = if i + 1 < end {
            u32::from(data[i + 1])
        } else {
            0
        };
        let b2 = if i + 2 < end {
            u32::from(data[i + 2])
        } else {
            0
        };
        let b3 = if i + 3 < end {
            u32::from(data[i + 3])
        } else {
            0
        };
        sum = sum.wrapping_add((b0 << 24) | (b1 << 16) | (b2 << 8) | b3);
        i += 4;
    }
    sum
}

// ============================================================================
// Deterministic QCF 1440 Page Em-Layout Math (`QCFPageLayout.ts` 1:1)
// ============================================================================

/// Computes the baseline inside a QCF line slot that centers the typical glyph ink
/// (`QCF_INK_ABOVE_EM = 1.19`, `QCF_INK_BELOW_EM = 0.45`, matching `QCFPageLayout.ts::qcfBaseline`).
pub fn qcf_baseline(top: f32, height: f32, font_size: f32) -> f32 {
    top + height * 0.5 + ((QCF_INK_ABOVE_EM - QCF_INK_BELOW_EM) * 0.5) * font_size
}

fn median_f32(values: &[f32]) -> f32 {
    if values.is_empty() {
        return 0.0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_by(|a, b| a.total_cmp(b));
    let mid = sorted.len() / 2;
    if sorted.len() % 2 == 1 {
        sorted[mid]
    } else {
        (sorted[mid - 1] + sorted[mid]) * 0.5
    }
}

/// Computes per-line, per-word horizontal advances in `em` units directly from raw QCF
/// TrueType (`p{page}.ttf`) bytes via a SINGLE `ttf_parser::Face::parse` call (`cmap` + `hmtx`).
///
/// Zero Swift CoreText round-trips, zero HarfBuzz/rustybuzz overhead, 100% safe off-main-thread
/// on both iOS and Android.
pub fn measure_qcf_page_advances_from_ttf(
    page: &QcfPageModel,
    ttf_bytes: &[u8],
) -> BayaanResult<Vec<Vec<f32>>> {
    let face = TtfFace::parse(ttf_bytes, 0).map_err(|err| BayaanError::IoError {
        message: format!(
            "failed to parse QCF font bytes for page {}: {err}",
            page.page_number
        ),
    })?;
    let upem = f32::from(face.units_per_em().max(1));

    let mut out = Vec::with_capacity(page.lines.len());
    for line in &page.lines {
        let mut word_ems = Vec::with_capacity(line.words.len());
        for word in &line.words {
            let mut sum_em: f32 = 0.0;
            for ch in word.glyph.chars() {
                if let Some(gid) = face.glyph_index(ch)
                    && let Some(adv) = face.glyph_hor_advance(gid)
                {
                    sum_em += f32::from(adv) / upem;
                }
            }
            if sum_em <= 0.0 {
                sum_em = (word.glyph.chars().count().max(1) as f32) * 0.95;
            }
            word_ems.push(sum_em);
        }
        out.push(word_ems);
    }
    Ok(out)
}

/// Fallback heuristic word advances in `em` units when a QCF font file has not been downloaded yet.
pub fn estimate_qcf_page_advances_fallback(page: &QcfPageModel) -> Vec<Vec<f32>> {
    page.lines
        .iter()
        .map(|line| {
            line.words
                .iter()
                .map(|w| (w.glyph.chars().count().max(1) as f32) * 0.95)
                .collect()
        })
        .collect()
}

/// Lays out all lines & word X positions on a QCF 1440 page given per-line measured
/// word advances in `em` units (matching `develop-ref/services/mushaf/QCFPageLayout.ts` 1:1).
///
/// `line_word_advances_em[line_idx][word_idx]` is the advance width of word `word_idx`
/// in ems (`hmtx_advance / units_per_em`).
#[allow(clippy::too_many_arguments)]
pub fn layout_qcf_page_em(
    page: &QcfPageModel,
    line_word_advances_em: &[Vec<f32>],
    content_width: f32,
    content_height: f32,
    content_margin_left: f32,
    padding_top: f32,
    base_line_height: f32,
    center_opening_pages: bool,
) -> Vec<QcfPlacedLineMetrics> {
    if page.lines.is_empty() || content_width <= 1.0 {
        return Vec::new();
    }

    let line_count = page.lines.len();
    let line_h = if base_line_height > 1.0 {
        base_line_height
    } else {
        content_height / (line_count.max(1) as f32)
    };

    let mut y_offset = padding_top;
    if center_opening_pages && page.page_number <= 2 {
        let block_h = line_h * (line_count as f32);
        if content_height > block_h {
            y_offset += (content_height - block_h) * 0.5;
        }
    }

    // Match DigitalKhatt's 400/17000 horizontal margins so switching fonts keeps the block aligned.
    let line_width = content_width * QCF_LINE_WIDTH_RATIO;
    let line_left = content_margin_left + (content_width - line_width) * 0.5;

    let mut line_ems = Vec::with_capacity(line_count);
    let mut full_line_ems = Vec::new();
    for (idx, line) in page.lines.iter().enumerate() {
        let advs = line_word_advances_em
            .get(idx)
            .map(Vec::as_slice)
            .unwrap_or(&[]);
        let word_count = line.words.len().min(advs.len());
        let sum_em: f32 = advs.iter().take(word_count).copied().sum();
        line_ems.push(sum_em);
        if line.line_type == QcfLineType::Ayah
            && !line.is_centered
            && word_count > 0
            && sum_em > 0.0
        {
            full_line_ems.push(sum_em);
        }
    }

    // Reference em width: widest full line within REFERENCE_TOLERANCE (1.5%) of the page median,
    // clamped to [QCF_MIN_LINE_EM, QCF_MAX_LINE_EM] (QCFPageLayout.ts:136-142).
    let reference_em = if !full_line_ems.is_empty() {
        let limit = median_f32(&full_line_ems) * (1.0 + QCF_REFERENCE_TOLERANCE);
        let widest = full_line_ems
            .iter()
            .copied()
            .filter(|&em| em <= limit)
            .fold(0.0_f32, f32::max);
        if widest > 0.0 {
            widest.clamp(QCF_MIN_LINE_EM, QCF_MAX_LINE_EM)
        } else {
            QCF_DEFAULT_LINE_EM
        }
    } else {
        QCF_DEFAULT_LINE_EM
    };
    let page_font_size = line_width / reference_em;

    let mut out = Vec::with_capacity(line_count);
    for (idx, line) in page.lines.iter().enumerate() {
        let y_top = y_offset + (idx as f32) * line_h;
        if line.line_type != QcfLineType::Ayah {
            out.push(QcfPlacedLineMetrics {
                line_index: idx as u32,
                line_number: line.line_number,
                line_type: line.line_type,
                is_centered: true,
                surah_number: line.surah_number,
                y_top,
                height: line_h,
                baseline: qcf_baseline(y_top, line_h, page_font_size),
                font_size: page_font_size,
                gap: 0.0,
                word_xs: Vec::new(),
                word_widths: Vec::new(),
            });
            continue;
        }

        let advs = line_word_advances_em
            .get(idx)
            .map(Vec::as_slice)
            .unwrap_or(&[]);
        let word_count = line.words.len().min(advs.len());
        let natural = line_ems[idx] * page_font_size;

        let (line_font_size, gap, mut cursor_right) = if word_count == 0 {
            (page_font_size, 0.0_f32, line_left + line_width)
        } else if line.is_centered || word_count == 1 {
            // Centered line keeps natural word spacing and shrinks uniformly only if wider than line_width.
            let width = natural.min(line_width);
            let size = if natural > line_width && natural > 0.0 {
                (page_font_size * line_width) / natural
            } else {
                page_font_size
            };
            (size, 0.0_f32, line_left + (line_width + width) * 0.5)
        } else {
            // Full justified line: spread extra width across word gaps, or squeeze up to 2% before shrinking glyphs.
            let extra = line_width - natural;
            let squeeze = -QCF_MAX_SQUEEZE * line_width;
            let gaps_count = (word_count - 1) as f32;
            if extra < squeeze && natural > 0.0 {
                let size = (page_font_size * line_width * (1.0 + QCF_MAX_SQUEEZE)) / natural;
                (size, squeeze / gaps_count, line_left + line_width)
            } else {
                (page_font_size, extra / gaps_count, line_left + line_width)
            }
        };

        let mut word_xs = Vec::with_capacity(word_count);
        let mut word_widths = Vec::with_capacity(word_count);
        for &em in advs.iter().take(word_count) {
            let w = em * line_font_size;
            let x = cursor_right - w;
            word_xs.push(x);
            word_widths.push(w);
            cursor_right -= w + gap;
        }

        out.push(QcfPlacedLineMetrics {
            line_index: idx as u32,
            line_number: line.line_number,
            line_type: line.line_type,
            is_centered: line.is_centered,
            surah_number: line.surah_number,
            y_top,
            height: line_h,
            baseline: qcf_baseline(y_top, line_h, line_font_size),
            font_size: line_font_size,
            gap,
            word_xs,
            word_widths,
        });
    }

    out
}

/// Full off-main-thread QCF page layout directly from raw TrueType font bytes (`p{page}.ttf`).
///
/// Parses the font **once** via `ttf-parser`, computes exact `hmtx` em-advances, and runs
/// `QCFPageLayout.ts` 1:1 placement returning a cacheable [`CachedQcfPageLayout`].
#[allow(clippy::too_many_arguments)]
pub fn layout_qcf_page_from_ttf_bytes(
    page: &QcfPageModel,
    ttf_bytes: Option<&[u8]>,
    content_width: f32,
    content_height: f32,
    content_margin_left: f32,
    padding_top: f32,
    base_line_height: f32,
    center_opening_pages: bool,
) -> BayaanResult<CachedQcfPageLayout> {
    let advances = match ttf_bytes {
        Some(bytes) if !bytes.is_empty() => measure_qcf_page_advances_from_ttf(page, bytes)?,
        _ => estimate_qcf_page_advances_fallback(page),
    };
    let lines = layout_qcf_page_em(
        page,
        &advances,
        content_width,
        content_height,
        content_margin_left,
        padding_top,
        base_line_height,
        center_opening_pages,
    );
    let line_width = content_width * QCF_LINE_WIDTH_RATIO;
    let line_left = content_margin_left + (content_width - line_width) * 0.5;
    let font_size = lines
        .iter()
        .find(|l| l.line_type == QcfLineType::Ayah && !l.is_centered)
        .or_else(|| lines.first())
        .map(|l| l.font_size)
        .unwrap_or_else(|| line_width / QCF_DEFAULT_LINE_EM);

    Ok(CachedQcfPageLayout {
        page_number: page.page_number,
        font_size,
        line_left,
        line_width,
        page: page.clone(),
        lines,
    })
}

/// Full off-main-thread QCF page layout directly from an on-disk `p{page}-v4.ttf` path.
#[allow(clippy::too_many_arguments)]
pub fn layout_qcf_page_from_ttf_file(
    page: &QcfPageModel,
    font_path: Option<&Path>,
    content_width: f32,
    content_height: f32,
    content_margin_left: f32,
    padding_top: f32,
    base_line_height: f32,
    center_opening_pages: bool,
) -> BayaanResult<CachedQcfPageLayout> {
    let bytes = match font_path {
        Some(path) => {
            let raw = fs::read(path).map_err(|e| BayaanError::IoError {
                message: format!("failed to read QCF font '{}': {e}", path.display()),
            })?;
            Some(raw)
        }
        None => None,
    };
    layout_qcf_page_from_ttf_bytes(
        page,
        bytes.as_deref(),
        content_width,
        content_height,
        content_margin_left,
        padding_top,
        base_line_height,
        center_opening_pages,
    )
}

/// Exact QCF tap hit-test matching `develop-ref/services/mushaf/QCFPageLayout.ts::qcfWordAt` 1:1.
///
/// Finds the line slot containing `y`, then the word nearest `x` on that line, returning `None`
/// on surah/basmala lines or when `x` is farther than `max(gap, font_size * 0.25)` from any word.
pub fn hit_test_qcf_placed_lines(
    page: &QcfPageModel,
    lines: &[QcfPlacedLineMetrics],
    x: f32,
    y: f32,
) -> Option<QcfWordHit> {
    let placed = lines
        .iter()
        .find(|line| y >= line.y_top && y < line.y_top + line.height)?;
    if placed.line_type != QcfLineType::Ayah || placed.word_xs.is_empty() {
        return None;
    }
    let model_line = page.lines.get(placed.line_index as usize)?;
    let word_count = placed
        .word_xs
        .len()
        .min(placed.word_widths.len())
        .min(model_line.words.len());
    if word_count == 0 {
        return None;
    }

    let slack = placed.gap.max(placed.font_size * 0.25);
    let mut best_idx: Option<usize> = None;
    let mut best_dist = f32::INFINITY;

    for idx in 0..word_count {
        let left = placed.word_xs[idx];
        let width = placed.word_widths[idx];
        let distance = if x < left {
            left - x
        } else if x > left + width {
            x - (left + width)
        } else {
            0.0
        };
        if distance < best_dist {
            best_dist = distance;
            best_idx = Some(idx);
        }
    }

    let idx = best_idx?;
    if best_dist > slack {
        return None;
    }
    let word = &model_line.words[idx];
    let verse_key = VerseKey::new(word.surah, word.ayah).ok()?;
    Some(QcfWordHit {
        line_index: placed.line_index,
        line_number: placed.line_number,
        word_index: idx as u32,
        word_id: word.id,
        verse_key,
        position: word.position,
        glyph: word.glyph.clone(),
        is_ayah_end: word.is_ayah_end,
        x: placed.word_xs[idx],
        y_top: placed.y_top,
        width: placed.word_widths[idx],
        height: placed.height,
    })
}

/// Cache key for [`BoundedQcfLayoutCache`], quantized to `0.1pt` so minor float noise hits O(1).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct QcfLayoutCacheKey {
    pub page_number: u16,
    pub width_tenths: i32,
    pub height_tenths: i32,
    pub margin_left_tenths: i32,
    pub padding_top_tenths: i32,
    pub base_line_height_tenths: i32,
    pub center_opening_pages: bool,
    pub has_font_metrics: bool,
}

impl QcfLayoutCacheKey {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        page_number: u16,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
        has_font_metrics: bool,
    ) -> Self {
        Self {
            page_number,
            width_tenths: (content_width * 10.0).round() as i32,
            height_tenths: (content_height * 10.0).round() as i32,
            margin_left_tenths: (content_margin_left * 10.0).round() as i32,
            padding_top_tenths: (padding_top * 10.0).round() as i32,
            base_line_height_tenths: (base_line_height * 10.0).round() as i32,
            center_opening_pages,
            has_font_metrics,
        }
    }
}

/// Bounded 24-entry LRU cache of placed QCF layouts enabling O(1) QCF tap hit-testing
/// and zero redundant `ttf-parser` passes during scroll/drag gestures.
pub struct BoundedQcfLayoutCache {
    cache: LruCache<QcfLayoutCacheKey, Arc<CachedQcfPageLayout>>,
}

impl Default for BoundedQcfLayoutCache {
    fn default() -> Self {
        Self::new(QCF_LAYOUT_CACHE_CAPACITY)
    }
}

impl BoundedQcfLayoutCache {
    pub fn new(capacity: usize) -> Self {
        let cap = NonZeroUsize::new(capacity.max(1)).unwrap_or(NonZeroUsize::MIN);
        Self {
            cache: LruCache::new(cap),
        }
    }

    pub fn get(&mut self, key: &QcfLayoutCacheKey) -> Option<Arc<CachedQcfPageLayout>> {
        self.cache.get(key).cloned()
    }

    /// Returns the most recently cached layout for `page_number` (used by O(1) `hit_test_qcf_page`
    /// when Swift/Kotlin passes page coordinates directly without re-passing all geometry params).
    pub fn latest_for_page(&self, page_number: u16) -> Option<Arc<CachedQcfPageLayout>> {
        self.cache
            .iter()
            .find(|(k, _)| k.page_number == page_number)
            .map(|(_, v)| Arc::clone(v))
    }

    pub fn insert(
        &mut self,
        key: QcfLayoutCacheKey,
        layout: Arc<CachedQcfPageLayout>,
    ) -> Arc<CachedQcfPageLayout> {
        self.cache.put(key, Arc::clone(&layout));
        layout
    }

    pub fn len(&self) -> usize {
        self.cache.len()
    }

    pub fn is_empty(&self) -> bool {
        self.cache.is_empty()
    }

    pub fn clear(&mut self) -> usize {
        let count = self.cache.len();
        self.cache.clear();
        count
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_qcf_pages_json_and_layouts_rtl() {
        let json = r#"{
          "pages": {
            "1": [
              {"line_number": 1, "line_type": "surah_name", "surah_number": 1, "is_centered": true, "words": []},
              {"line_number": 2, "line_type": "ayah", "is_centered": true, "words": [
                {"id": 1, "surah": 1, "ayah": 1, "position": 1, "glyph": "\uFC41", "is_ayah_end": false},
                {"id": 2, "surah": 1, "ayah": 1, "position": 2, "glyph": "\uFC42", "is_ayah_end": true}
              ]}
            ]
          }
        }"#;
        let idx = QcfPagesIndex::from_json(json).expect("valid qcf json");
        assert_eq!(idx.page_count(), 1);
        assert_eq!(idx.line_count(1), 2);
        let page = idx.page(1).expect("page 1 exists");
        assert_eq!(page.lines[1].words.len(), 2);

        let placed = layout_qcf_page_em(
            page,
            &[vec![], vec![2.5, 2.0]],
            360.0,
            600.0,
            10.0,
            100.0,
            40.0,
            true,
        );
        assert_eq!(placed.len(), 2);
        assert_eq!(placed[1].word_xs.len(), 2);
        // RTL: first word is placed further right than second word
        assert!(placed[1].word_xs[0] > placed[1].word_xs[1]);
    }

    #[test]
    fn patches_colr_and_cpal_for_mono_and_dark() {
        // Minimal synthetic sfnt with 3 tables: head (12 bytes), COLR (4 bytes), CPAL (32 bytes)
        let mut font = Vec::new();
        // sfnt header: scaler + numTables(3) + searchRange/entrySelector/rangeShift
        font.extend_from_slice(&[0x00, 0x01, 0x00, 0x00]);
        font.extend_from_slice(&3u16.to_be_bytes());
        font.extend_from_slice(&[0u8; 6]);
        // Table directory starts at 12, 3 * 16 = 48 bytes -> tables start at 60
        let head_off: u32 = 60;
        let colr_off: u32 = 72;
        let cpal_off: u32 = 76;
        // head record
        font.extend_from_slice(b"head");
        font.extend_from_slice(&0u32.to_be_bytes());
        font.extend_from_slice(&head_off.to_be_bytes());
        font.extend_from_slice(&12u32.to_be_bytes());
        // COLR record
        font.extend_from_slice(b"COLR");
        font.extend_from_slice(&0u32.to_be_bytes());
        font.extend_from_slice(&colr_off.to_be_bytes());
        font.extend_from_slice(&4u32.to_be_bytes());
        // CPAL record
        font.extend_from_slice(b"CPAL");
        font.extend_from_slice(&0u32.to_be_bytes());
        font.extend_from_slice(&cpal_off.to_be_bytes());
        font.extend_from_slice(&24u32.to_be_bytes());
        // head payload (12 bytes)
        font.extend_from_slice(&[0u8; 12]);
        // COLR payload (4 bytes)
        font.extend_from_slice(&[1, 2, 3, 4]);
        // CPAL payload (24 bytes): version=0, numEntries=1, numPalettes=2, numColorRecords=2, offsetFirstColor=16
        font.extend_from_slice(&0u16.to_be_bytes());
        font.extend_from_slice(&1u16.to_be_bytes());
        font.extend_from_slice(&2u16.to_be_bytes());
        font.extend_from_slice(&2u16.to_be_bytes());
        font.extend_from_slice(&16u32.to_be_bytes());
        // palette 0 starts at index 0, palette 1 starts at index 1
        font.extend_from_slice(&0u16.to_be_bytes());
        font.extend_from_slice(&1u16.to_be_bytes());
        // color record 0 (light) = [0x10, 0x20, 0x30, 0xFF], record 1 (dark) = [0xAA, 0xBB, 0xCC, 0xFF]
        font.extend_from_slice(&[0x10, 0x20, 0x30, 0xFF]);
        font.extend_from_slice(&[0xAA, 0xBB, 0xCC, 0xFF]);

        let mono = patch_qcf_font_bytes(&font, QcfFontVariant::V4Mono);
        assert_eq!(&mono[28..32], b"COLX");
        assert_eq!(&mono[44..48], b"CPAX");
        // Verify head checksum adjustment satisfies sfnt invariant (full sum == 0xB1B0AFBA)
        assert_eq!(sfnt_checksum(&mono, 0, mono.len()), 0xB1B0_AFBA);

        let dark = patch_qcf_font_bytes(&font, QcfFontVariant::V4Dark);
        // colorRecordIndices[0] (2 bytes at cpal_off + 12) now points to palette 1 (index 1)
        assert_eq!(read_u16_be(&dark, 76 + 12), 1);
        assert_eq!(read_u16_be(&dark, 76 + 14), 1);
        // Original color record bytes stay untouched (matching QCFColorPalette.ts:108)
        assert_eq!(&dark[76 + 16..76 + 20], &[0x10, 0x20, 0x30, 0xFF]);
        assert_eq!(&dark[76 + 20..76 + 24], &[0xAA, 0xBB, 0xCC, 0xFF]);
        assert_eq!(sfnt_checksum(&dark, 0, dark.len()), 0xB1B0_AFBA);

        // Out-of-bounds numColorRecords (palette 1 index + entries > numColorRecords) is safely rejected
        let mut bad_cpal = font.clone();
        // Set palette 1 start index = 5 (exceeds numColorRecords = 2)
        write_u16_be(&mut bad_cpal, 76 + 14, 5);
        let rejected = patch_qcf_font_bytes(&bad_cpal, QcfFontVariant::V4Dark);
        assert_eq!(
            read_u16_be(&rejected, 76 + 12),
            0,
            "invalid palette 1 index must not overwrite colorRecordIndices[0]"
        );
    }

    #[test]
    fn compact_qcf_pages_marks_ayah_end_tokens_accurately() {
        let compact = r#"{
          "format": 2,
          "pages": [
            {
              "p": 1,
              "l": [
                {"n": 1, "k": "s", "s": 1, "c": 1},
                {"n": 2, "k": "a", "c": 1, "w": [
                  [1, "1:1:1", "\uFC41"],
                  [2, "1:1:2", "\uFC42"],
                  [3, "1:1:3", "\uFC43"],
                  [4, "1:1:4", "\uFC44"],
                  [5, "1:1:5", "\uFC45"]
                ]},
                {"n": 3, "k": "a", "c": 1, "w": [
                  [6, "1:2:1", "\uFC46"],
                  [7, "1:2:2", "\uFC47"]
                ]}
              ]
            },
            {
              "p": 2,
              "l": [
                {"n": 1, "k": "a", "w": [
                  [8, "1:2:3", "\uFC48"]
                ]}
              ]
            }
          ]
        }"#;
        let idx = QcfPagesIndex::from_json(compact).expect("parse compact qcf");
        let p1 = idx.page(1).expect("page 1");
        let l2 = &p1.lines[1];
        assert!(!l2.words[0].is_ayah_end);
        assert!(!l2.words[1].is_ayah_end);
        assert!(!l2.words[2].is_ayah_end);
        assert!(!l2.words[3].is_ayah_end);
        assert!(l2.words[4].is_ayah_end, "1:1:5 must be marked is_ayah_end");
        // Cross-page verse 1:2 continues onto page 2 -> 1:2:2 is NOT end, 1:2:3 IS end
        assert!(!p1.lines[2].words[1].is_ayah_end);
        let p2 = idx.page(2).expect("page 2");
        assert!(p2.lines[0].words[0].is_ayah_end);
    }
}
