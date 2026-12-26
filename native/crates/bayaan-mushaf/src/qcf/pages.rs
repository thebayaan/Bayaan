//! `qcf-pages.json` parsing into `QcfPagesIndex`.

use std::collections::HashMap;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult};
use serde::Deserialize;

use super::{QcfLine, QcfLineType, QcfPageModel, QcfWord};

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
