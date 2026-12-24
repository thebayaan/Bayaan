//! `em`-based QCF page layout and advance measurement.

use std::fs;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult};
use ttf_parser::Face as TtfFace;

use super::{
    CachedQcfPageLayout, QCF_DEFAULT_LINE_EM, QCF_INK_ABOVE_EM, QCF_INK_BELOW_EM,
    QCF_LINE_WIDTH_RATIO, QCF_MAX_LINE_EM, QCF_MAX_SQUEEZE, QCF_MIN_LINE_EM,
    QCF_REFERENCE_TOLERANCE, QcfLineType, QcfPageModel, QcfPlacedLineMetrics,
};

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
