//! Pure-data share-card layout: [`plan_card`] turns host-measured text widths into a [`CardPlan`]
//! (canvas size, rects, font sizes, wrapped line breaks, watermark placement) that the host
//! (Kotlin `Canvas`) only has to paint. No platform calls, no font access.
//!
//! ## Measuring protocol
//! The host measures every word at [`MEASURE_REF_SIZE`] (100 px) with the real `Paint`
//! (Arabic: Digital Khatt typeface). Glyph advances scale linearly with font size, so the
//! planner can try many candidate font sizes without another round-trip to the host.

use super::starburst::{StarburstPlacement, starburst_centered, starburst_in_box};
use super::theme::{CardBackground, CardPalette, CardTheme, ThemeMode, resolve_theme_ref};
use super::wrap::{LineBreak, wrap_scaled};

/// Font size (px) at which the host measures all widths it passes in.
pub const MEASURE_REF_SIZE: f32 = 100.0;

// --- Production tokens (shareCardConstants.ts) -----------------------------------------------
/// Arabic verse line-height multiplier (`CARD_VERSE_LINE_HEIGHT`).
pub const VERSE_LINE_HEIGHT: f32 = 1.8;
/// Basmallah size relative to verse size (`CARD_BASMALLAH_FONT_RATIO`).
pub const BASMALLAH_FONT_RATIO: f32 = 0.85;
/// Gap under the basmallah (`CARD_BASMALLAH_BOTTOM_GAP`).
pub const BASMALLAH_BOTTOM_GAP: f32 = 12.0;
/// Gap between header and verse text (`CARD_HEADER_BOTTOM_GAP`).
pub const HEADER_BOTTOM_GAP: f32 = 40.0;
/// Gap between verse text and what follows (`CARD_VERSE_BOTTOM_GAP`).
pub const VERSE_BOTTOM_GAP: f32 = 30.0;
/// Watermark text size (`CARD_WATERMARK_FONT_SIZE`).
pub const WATERMARK_FONT_SIZE: f32 = 22.0;
/// Watermark starburst box (`CARD_WATERMARK_ICON_SIZE`).
pub const WATERMARK_ICON_SIZE: f32 = 28.0;
/// Gap between watermark icon and text (`CARD_WATERMARK_GAP`).
pub const WATERMARK_GAP: f32 = 8.0;

// --- Native extras ---------------------------------------------------------------------------
/// Translation line-height multiplier.
pub const TRANSLATION_LINE_HEIGHT: f32 = 1.45;
/// Gap between consecutive translation blocks.
pub const TRANSLATION_GAP: f32 = 16.0;
/// Smallest verse font tried before the plan is flagged `overflow`.
pub const MIN_VERSE_FONT_SIZE: f32 = 18.0;
/// Font-size search step.
pub const FONT_STEP: f32 = 2.0;
/// Header citation font size (upper bound).
pub const CITATION_FONT_SIZE: f32 = 34.0;
/// Header citation line-height multiplier.
pub const CITATION_LINE_HEIGHT: f32 = 1.4;
/// Gap between header citation and its rule.
pub const HEADER_RULE_GAP: f32 = 16.0;
/// Header rule thickness.
pub const HEADER_RULE_THICKNESS: f32 = 2.0;
/// Header rule width.
pub const HEADER_RULE_WIDTH: f32 = 96.0;
/// Opacity of the large background starburst.
pub const BACKDROP_ALPHA: f32 = 0.06;
const FOOTER_HEIGHT: f32 = 36.0;
const FOOTER_GAP: f32 = 24.0;
const WATERMARK_TEXT_LINE_HEIGHT: f32 = 1.3;

/// Output canvas shape.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CardAspect {
    /// 1080 × 1080
    Square1x1,
    /// 1080 × 1920
    Story9x16,
    /// 1920 × 1080
    Landscape16x9,
}

/// Pixel size of a canvas.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CanvasSize {
    pub width: u32,
    pub height: u32,
}

/// Axis-aligned rectangle in canvas pixels (top-left origin).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

impl Rect {
    pub fn bottom(&self) -> f32 {
        self.y + self.height
    }

    pub fn right(&self) -> f32 {
        self.x + self.width
    }
}

/// Words of one text run measured by the host at [`MEASURE_REF_SIZE`].
#[derive(Debug, Clone, PartialEq, Default)]
pub struct TextMeasure {
    /// Advance width of each whitespace-separated word, in logical order.
    pub word_widths: Vec<f32>,
    /// Advance width of a single space.
    pub space_width: f32,
}

/// Everything [`plan_card`] needs; no platform objects.
#[derive(Debug, Clone, PartialEq)]
pub struct CardRequest {
    pub aspect: CardAspect,
    pub theme: CardTheme,
    pub surah_number: u32,
    /// Display name used in the citation (e.g. `Al-Baqarah`).
    pub surah_name: String,
    pub ayah_start: u32,
    /// Inclusive; `<= ayah_start` means a single verse.
    pub ayah_end: u32,
    pub verse: TextMeasure,
    /// One entry per translation (empty entries are skipped).
    pub translations: Vec<TextMeasure>,
    /// Width of the basmallah line at ref size; `0` = no basmallah.
    pub basmallah_width: f32,
    /// Width of `surah_name` at ref size (caps the citation font); `0` = unknown.
    pub surah_name_width: f32,
    pub show_watermark: bool,
    /// Width of the "made with Bayaan" text at ref size.
    pub watermark_text_width: f32,
}

/// A wrapped block of text (verse or one translation).
#[derive(Debug, Clone, PartialEq)]
pub struct TextBlockPlan {
    pub font_size: f32,
    pub line_height: f32,
    pub rect: Rect,
    /// Lines in top-to-bottom order; line `i` occupies `rect.y + i * line_height`.
    pub lines: Vec<LineBreak>,
}

/// Header: citation text over a short rule.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct HeaderPlan {
    pub citation_font_size: f32,
    pub citation_rect: Rect,
    pub rule_rect: Rect,
}

/// Single centered basmallah line.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BasmallahPlan {
    pub font_size: f32,
    pub rect: Rect,
}

/// Footer "logo + made with Bayaan".
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct WatermarkPlan {
    pub icon: StarburstPlacement,
    pub text_font_size: f32,
    pub text_rect: Rect,
}

/// Pure-data description of the whole card.
#[derive(Debug, Clone, PartialEq)]
pub struct CardPlan {
    pub width: u32,
    pub height: u32,
    /// Horizontal padding.
    pub padding: f32,
    pub content_rect: Rect,
    pub background: CardBackground,
    pub palette: CardPalette,
    /// `Surah Name S:A` / `Surah Name S:A–B`.
    pub citation: String,
    pub header: HeaderPlan,
    pub basmallah: Option<BasmallahPlan>,
    pub verse: TextBlockPlan,
    pub translations: Vec<TextBlockPlan>,
    pub watermark: Option<WatermarkPlan>,
    /// Large faint starburst drawn behind the text at [`CardPlan::backdrop_alpha`].
    pub backdrop: StarburstPlacement,
    pub backdrop_alpha: f32,
    /// `true` when even the minimum font size does not fit the canvas (host may still draw).
    pub overflow: bool,
}

struct Metrics {
    pad_x: f32,
    pad_y: f32,
    max_verse: f32,
}

fn metrics(aspect: CardAspect) -> Metrics {
    match aspect {
        CardAspect::Square1x1 => Metrics {
            pad_x: 60.0,
            pad_y: 60.0,
            max_verse: 88.0,
        },
        // Extra vertical inset keeps text clear of the story UI chrome.
        CardAspect::Story9x16 => Metrics {
            pad_x: 60.0,
            pad_y: 180.0,
            max_verse: 96.0,
        },
        CardAspect::Landscape16x9 => Metrics {
            pad_x: 120.0,
            pad_y: 64.0,
            max_verse: 80.0,
        },
    }
}

/// Pixel size of a canvas aspect.
pub fn canvas_size(aspect: CardAspect) -> CanvasSize {
    match aspect {
        CardAspect::Square1x1 => CanvasSize {
            width: 1080,
            height: 1080,
        },
        CardAspect::Story9x16 => CanvasSize {
            width: 1080,
            height: 1920,
        },
        CardAspect::Landscape16x9 => CanvasSize {
            width: 1920,
            height: 1080,
        },
    }
}

/// `"{name} {surah}:{ayah}"`, or `"{name} {surah}:{a}–{b}"` for a range (en dash).
/// An empty name yields just `"{surah}:{ayah}"`.
pub fn format_citation(
    surah_name: String,
    surah_number: u32,
    ayah_start: u32,
    ayah_end: u32,
) -> String {
    let reference = if ayah_end > ayah_start {
        format!("{surah_number}:{ayah_start}\u{2013}{ayah_end}")
    } else {
        format!("{surah_number}:{ayah_start}")
    };
    let name = surah_name.trim();
    if name.is_empty() {
        reference
    } else {
        format!("{name} {reference}")
    }
}

fn sane(v: f32) -> f32 {
    if v.is_finite() && v > 0.0 { v } else { 0.0 }
}

fn block_height(lines: usize, line_height: f32) -> f32 {
    lines as f32 * line_height
}

struct Candidate {
    size: f32,
    verse_lines: Vec<LineBreak>,
    trans_size: f32,
    trans_lines: Vec<Vec<LineBreak>>,
    basmallah_font: f32,
    total_height: f32,
    widest: f32,
}

struct FitInput<'a> {
    req: &'a CardRequest,
    translations: Vec<&'a TextMeasure>,
    content_w: f32,
    header_h: f32,
}

fn candidate(input: &FitInput<'_>, size: f32) -> Candidate {
    let factor = size / MEASURE_REF_SIZE;
    let verse = &input.req.verse;
    let verse_lines = wrap_scaled(
        &verse.word_widths,
        verse.space_width,
        factor,
        input.content_w,
    );
    let widest = verse_lines.iter().fold(0.0f32, |m, l| m.max(l.width));
    let mut total = input.header_h + HEADER_BOTTOM_GAP;

    let mut basmallah_font = 0.0;
    let basmallah_width = sane(input.req.basmallah_width);
    if basmallah_width > 0.0 {
        basmallah_font = size * BASMALLAH_FONT_RATIO;
        let w = basmallah_width * basmallah_font / MEASURE_REF_SIZE;
        if w > input.content_w {
            basmallah_font *= input.content_w / w;
        }
        total += basmallah_font * VERSE_LINE_HEIGHT + BASMALLAH_BOTTOM_GAP;
    }

    total += block_height(verse_lines.len(), size * VERSE_LINE_HEIGHT);

    let trans_size = (size * 0.5).clamp(18.0, 34.0);
    let trans_factor = trans_size / MEASURE_REF_SIZE;
    let mut trans_lines = Vec::with_capacity(input.translations.len());
    for (i, t) in input.translations.iter().enumerate() {
        let lines = wrap_scaled(&t.word_widths, t.space_width, trans_factor, input.content_w);
        total += if i == 0 {
            VERSE_BOTTOM_GAP
        } else {
            TRANSLATION_GAP
        };
        total += block_height(lines.len(), trans_size * TRANSLATION_LINE_HEIGHT);
        trans_lines.push(lines);
    }

    Candidate {
        size,
        verse_lines,
        trans_size,
        trans_lines,
        basmallah_font,
        total_height: total,
        widest,
    }
}

fn fits(c: &Candidate, body_h: f32, content_w: f32) -> bool {
    c.total_height <= body_h && c.widest <= content_w + 0.5
}

/// Lays the whole card out. Deterministic and allocation-light (`O(candidates × words)`).
pub fn plan_card_ref(req: &CardRequest) -> CardPlan {
    let canvas = canvas_size(req.aspect);
    let m = metrics(req.aspect);
    let (w, h) = (canvas.width as f32, canvas.height as f32);
    let content = Rect {
        x: m.pad_x,
        y: m.pad_y,
        width: w - 2.0 * m.pad_x,
        height: h - 2.0 * m.pad_y,
    };
    let resolved = resolve_theme_ref(&req.theme);

    let citation = format_citation(
        req.surah_name.clone(),
        req.surah_number,
        req.ayah_start,
        req.ayah_end,
    );

    // Citation font: production size unless the name would overrun the content width.
    let name_chars = req.surah_name.trim().chars().count();
    let suffix_chars = citation.chars().count().saturating_sub(name_chars);
    let mut cite_font = CITATION_FONT_SIZE;
    let est_w = sane(req.surah_name_width) * cite_font / MEASURE_REF_SIZE
        + suffix_chars as f32 * 0.62 * cite_font;
    let max_cite_w = content.width * 0.9;
    if est_w > max_cite_w {
        cite_font = (cite_font * max_cite_w / est_w).max(20.0);
    }
    let cite_h = cite_font * CITATION_LINE_HEIGHT;
    let header_h = cite_h + HEADER_RULE_GAP + HEADER_RULE_THICKNESS;

    // Footer.
    let footer_h = if req.show_watermark {
        FOOTER_HEIGHT
    } else {
        0.0
    };
    let footer_y = content.bottom() - footer_h;
    let body_top = content.y;
    let body_bottom = if req.show_watermark {
        footer_y - FOOTER_GAP
    } else {
        content.bottom()
    };
    let body_h = (body_bottom - body_top).max(0.0);

    let input = FitInput {
        req,
        translations: req
            .translations
            .iter()
            .filter(|t| !t.word_widths.is_empty())
            .collect(),
        content_w: content.width,
        header_h,
    };

    let mut size = m.max_verse;
    let (chosen, overflow) = loop {
        let c = candidate(&input, size);
        let ok = fits(&c, body_h, content.width);
        if ok || size <= MIN_VERSE_FONT_SIZE + 0.01 {
            break (c, !ok);
        }
        size -= FONT_STEP;
    };

    // Vertical placement: center the group in the body.
    let mut y = body_top + ((body_h - chosen.total_height) / 2.0).max(0.0);

    let header = HeaderPlan {
        citation_font_size: cite_font,
        citation_rect: Rect {
            x: content.x,
            y,
            width: content.width,
            height: cite_h,
        },
        rule_rect: Rect {
            x: content.x + (content.width - HEADER_RULE_WIDTH) / 2.0,
            y: y + cite_h + HEADER_RULE_GAP,
            width: HEADER_RULE_WIDTH,
            height: HEADER_RULE_THICKNESS,
        },
    };
    y += header_h + HEADER_BOTTOM_GAP;

    let basmallah = if chosen.basmallah_font > 0.0 {
        let bw = sane(req.basmallah_width) * chosen.basmallah_font / MEASURE_REF_SIZE;
        let bh = chosen.basmallah_font * VERSE_LINE_HEIGHT;
        let plan = BasmallahPlan {
            font_size: chosen.basmallah_font,
            rect: Rect {
                x: content.x + (content.width - bw) / 2.0,
                y,
                width: bw,
                height: bh,
            },
        };
        y += bh + BASMALLAH_BOTTOM_GAP;
        Some(plan)
    } else {
        None
    };

    let verse_lh = chosen.size * VERSE_LINE_HEIGHT;
    let verse_h = block_height(chosen.verse_lines.len(), verse_lh);
    let verse = TextBlockPlan {
        font_size: chosen.size,
        line_height: verse_lh,
        rect: Rect {
            x: content.x,
            y,
            width: content.width,
            height: verse_h,
        },
        lines: chosen.verse_lines,
    };
    y += verse_h;

    let trans_lh = chosen.trans_size * TRANSLATION_LINE_HEIGHT;
    let mut translations = Vec::with_capacity(chosen.trans_lines.len());
    for (i, lines) in chosen.trans_lines.into_iter().enumerate() {
        y += if i == 0 {
            VERSE_BOTTOM_GAP
        } else {
            TRANSLATION_GAP
        };
        let th = block_height(lines.len(), trans_lh);
        translations.push(TextBlockPlan {
            font_size: chosen.trans_size,
            line_height: trans_lh,
            rect: Rect {
                x: content.x,
                y,
                width: content.width,
                height: th,
            },
            lines,
        });
        y += th;
    }

    let watermark = if req.show_watermark {
        let text_w = sane(req.watermark_text_width) * WATERMARK_FONT_SIZE / MEASURE_REF_SIZE;
        let total_w = WATERMARK_ICON_SIZE + WATERMARK_GAP + text_w;
        let start_x = content.x + (content.width - total_w) / 2.0;
        let text_h = WATERMARK_FONT_SIZE * WATERMARK_TEXT_LINE_HEIGHT;
        Some(WatermarkPlan {
            icon: starburst_in_box(
                start_x,
                footer_y + (footer_h - WATERMARK_ICON_SIZE) / 2.0,
                WATERMARK_ICON_SIZE,
            ),
            text_font_size: WATERMARK_FONT_SIZE,
            text_rect: Rect {
                x: start_x + WATERMARK_ICON_SIZE + WATERMARK_GAP,
                y: footer_y + (footer_h - text_h) / 2.0,
                width: text_w,
                height: text_h,
            },
        })
    } else {
        None
    };

    let backdrop_w = (content.width * 0.9).min(body_h * 0.9 * 1023.0 / 872.0);
    let backdrop = starburst_centered(w / 2.0, h / 2.0, backdrop_w);

    CardPlan {
        width: canvas.width,
        height: canvas.height,
        padding: m.pad_x,
        content_rect: content,
        background: resolved.background,
        palette: resolved.palette,
        citation,
        header,
        basmallah,
        verse,
        translations,
        watermark,
        backdrop,
        backdrop_alpha: BACKDROP_ALPHA,
        overflow,
    }
}

/// Entry point taking an owned [`CardRequest`].
pub fn plan_card(request: CardRequest) -> CardPlan {
    plan_card_ref(&request)
}

/// Convenience: palette mode of a request's theme.
pub fn request_mode(req: &CardRequest) -> ThemeMode {
    resolve_theme_ref(&req.theme).palette.mode
}

#[cfg(test)]
mod tests {
    use super::*;

    fn words(n: usize) -> TextMeasure {
        TextMeasure {
            word_widths: (0..n).map(|i| 45.0 + (i % 5) as f32 * 6.0).collect(),
            space_width: 25.0,
        }
    }

    fn latin(n: usize) -> TextMeasure {
        TextMeasure {
            word_widths: (0..n).map(|i| 220.0 + (i % 4) as f32 * 40.0).collect(),
            space_width: 28.0,
        }
    }

    fn req(aspect: CardAspect, verse_words: usize, translations: Vec<TextMeasure>) -> CardRequest {
        CardRequest {
            aspect,
            theme: CardTheme::Classic {
                mode: ThemeMode::Light,
            },
            surah_number: 2,
            surah_name: "Al-Baqarah".into(),
            ayah_start: 255,
            ayah_end: 255,
            verse: words(verse_words),
            translations,
            basmallah_width: 0.0,
            surah_name_width: 480.0,
            show_watermark: true,
            watermark_text_width: 760.0,
        }
    }

    fn inside(r: &Rect, outer: &Rect) -> bool {
        r.x >= outer.x - 0.01
            && r.y >= outer.y - 0.01
            && r.right() <= outer.right() + 0.01
            && r.bottom() <= outer.bottom() + 0.01
    }

    #[test]
    fn canvas_sizes() {
        assert_eq!(
            canvas_size(CardAspect::Square1x1),
            CanvasSize {
                width: 1080,
                height: 1080
            }
        );
        assert_eq!(
            canvas_size(CardAspect::Story9x16),
            CanvasSize {
                width: 1080,
                height: 1920
            }
        );
        assert_eq!(
            canvas_size(CardAspect::Landscape16x9),
            CanvasSize {
                width: 1920,
                height: 1080
            }
        );
        let p = plan_card_ref(&req(CardAspect::Story9x16, 10, vec![]));
        assert_eq!((p.width, p.height), (1080, 1920));
    }

    #[test]
    fn citation_formats() {
        assert_eq!(
            format_citation("Al-Baqarah".into(), 2, 255, 255),
            "Al-Baqarah 2:255"
        );
        assert_eq!(
            format_citation("Al-Fatihah".into(), 1, 1, 7),
            "Al-Fatihah 1:1\u{2013}7"
        );
        assert_eq!(format_citation("  ".into(), 112, 1, 0), "112:1");
        assert_eq!(
            plan_card_ref(&req(CardAspect::Square1x1, 5, vec![])).citation,
            "Al-Baqarah 2:255"
        );
    }

    #[test]
    fn short_verse_uses_max_font() {
        let p = plan_card_ref(&req(CardAspect::Square1x1, 3, vec![]));
        assert_eq!(p.verse.font_size, 88.0);
        assert!(!p.overflow);
    }

    #[test]
    fn font_shrinks_monotonically_with_length() {
        let mut last = f32::MAX;
        for n in [4usize, 12, 25, 50, 90, 160] {
            let p = plan_card_ref(&req(CardAspect::Square1x1, n, vec![]));
            assert!(p.verse.font_size <= last, "n={n}");
            last = p.verse.font_size;
        }
        assert!(last < 88.0);
    }

    #[test]
    fn story_fits_larger_text_than_square() {
        let sq = plan_card_ref(&req(CardAspect::Square1x1, 60, vec![]));
        let st = plan_card_ref(&req(CardAspect::Story9x16, 60, vec![]));
        assert!(st.verse.font_size >= sq.verse.font_size);
    }

    #[test]
    fn everything_inside_content_and_stacked_in_order() {
        for aspect in [
            CardAspect::Square1x1,
            CardAspect::Story9x16,
            CardAspect::Landscape16x9,
        ] {
            let mut r = req(aspect, 40, vec![latin(30), latin(18)]);
            r.basmallah_width = 700.0;
            let p = plan_card_ref(&r);
            assert!(!p.overflow, "{aspect:?}");
            let c = &p.content_rect;
            assert!(inside(&p.header.citation_rect, c));
            assert!(inside(&p.header.rule_rect, c));
            let b = p.basmallah.expect("basmallah");
            assert!(inside(&b.rect, c));
            assert!(inside(&p.verse.rect, c));
            let wm = p.watermark.expect("watermark");
            assert!(inside(&wm.text_rect, c));
            let mut prev = p.header.rule_rect.bottom();
            for rect in [&b.rect, &p.verse.rect] {
                assert!(rect.y >= prev - 0.01, "{aspect:?}");
                prev = rect.bottom();
            }
            assert_eq!(p.translations.len(), 2);
            for t in &p.translations {
                assert!(t.rect.y >= prev - 0.01);
                assert!(inside(&t.rect, c));
                prev = t.rect.bottom();
            }
            assert!(
                prev <= wm.icon.y + 0.01,
                "text must end above watermark: {aspect:?}"
            );
        }
    }

    #[test]
    fn verse_lines_cover_every_word_within_width() {
        let p = plan_card_ref(&req(CardAspect::Square1x1, 73, vec![]));
        let mut next = 0u32;
        for l in &p.verse.lines {
            assert_eq!(l.start, next);
            assert!(l.width <= p.content_rect.width + 0.5);
            next = l.end;
        }
        assert_eq!(next, 73);
        assert!((p.verse.line_height - p.verse.font_size * 1.8).abs() < 1e-3);
        assert!(
            (p.verse.rect.height - p.verse.lines.len() as f32 * p.verse.line_height).abs() < 1e-3
        );
    }

    #[test]
    fn translations_reduce_verse_font() {
        let without = plan_card_ref(&req(CardAspect::Square1x1, 45, vec![]));
        let with = plan_card_ref(&req(CardAspect::Square1x1, 45, vec![latin(80)]));
        assert!(with.verse.font_size <= without.verse.font_size);
        assert!(with.translations[0].font_size >= 18.0 && with.translations[0].font_size <= 34.0);
    }

    #[test]
    fn empty_translations_skipped() {
        let p = plan_card_ref(&req(
            CardAspect::Square1x1,
            10,
            vec![TextMeasure::default(), latin(5)],
        ));
        assert_eq!(p.translations.len(), 1);
    }

    #[test]
    fn absurd_text_flags_overflow_at_min_font() {
        let p = plan_card_ref(&req(CardAspect::Square1x1, 4000, vec![]));
        assert!(p.overflow);
        assert_eq!(p.verse.font_size, MIN_VERSE_FONT_SIZE);
    }

    #[test]
    fn oversized_single_word_shrinks_font() {
        let mut r = req(CardAspect::Square1x1, 0, vec![]);
        r.verse = TextMeasure {
            word_widths: vec![2400.0],
            space_width: 25.0,
        };
        let p = plan_card_ref(&r);
        // 2400 * s/100 <= 960 -> s <= 40
        assert!(p.verse.font_size <= 40.0);
        assert!(!p.overflow);
    }

    #[test]
    fn empty_verse_does_not_panic() {
        let p = plan_card_ref(&req(CardAspect::Landscape16x9, 0, vec![]));
        assert!(p.verse.lines.is_empty());
        assert_eq!(p.verse.rect.height, 0.0);
    }

    #[test]
    fn watermark_centered_and_optional() {
        let p = plan_card_ref(&req(CardAspect::Square1x1, 10, vec![]));
        let wm = p.watermark.expect("wm");
        let left = wm.icon.x;
        let right = wm.text_rect.right();
        let mid = (left + right) / 2.0;
        assert!((mid - 540.0).abs() < 0.01);
        assert!((wm.icon.scale - 28.0 / 1023.0).abs() < 1e-6);
        let mut r = req(CardAspect::Square1x1, 10, vec![]);
        r.show_watermark = false;
        assert!(plan_card_ref(&r).watermark.is_none());
    }

    #[test]
    fn group_is_vertically_centered() {
        let p = plan_card_ref(&req(CardAspect::Story9x16, 6, vec![]));
        let top_gap = p.header.citation_rect.y - p.content_rect.y;
        assert!(top_gap > 0.0);
        let footer_top = p.watermark.expect("wm").icon.y;
        let bottom_gap = footer_top - p.verse.rect.bottom();
        assert!(bottom_gap > top_gap - 1.0);
    }

    #[test]
    fn theme_flows_into_plan() {
        let mut r = req(CardAspect::Square1x1, 5, vec![]);
        r.theme = CardTheme::Reading {
            theme_id: "parchment".into(),
        };
        let p = plan_card_ref(&r);
        assert_eq!(p.background, CardBackground::Solid { color: 0xFFF5E6C8 });
        assert_eq!(p.palette.text, 0xFF2C1810);
        assert_eq!(request_mode(&r), ThemeMode::Light);
        assert!((p.backdrop.x + p.backdrop.width / 2.0 - 540.0).abs() < 0.01);
    }

    #[test]
    fn deterministic() {
        let r = req(CardAspect::Landscape16x9, 55, vec![latin(40)]);
        assert_eq!(plan_card_ref(&r), plan_card_ref(&r));
    }

    #[test]
    fn long_name_caps_citation_font() {
        let mut r = req(CardAspect::Square1x1, 5, vec![]);
        r.surah_name_width = 9000.0;
        let p = plan_card_ref(&r);
        assert!(p.header.citation_font_size < CITATION_FONT_SIZE);
        assert!(p.header.citation_font_size >= 20.0);
    }
}
