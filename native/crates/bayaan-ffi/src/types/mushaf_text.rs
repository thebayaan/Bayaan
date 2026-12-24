//! Tajweed, Allah-name spans and shaped page text.

use std::collections::HashMap;

use bayaan_models::{MushafLineType, MushafScript, RewayahId, VerseKey};
use bayaan_mushaf::{
    AllahNameHighlightOption, AllahNameSpan, KashidaStretchMetrics, PositionedGlyph, ShapedLine,
    ShapedPage, TajweedSpan,
};
use bayaan_quran::{
    TAJWEED_RULE_DEFINITIONS, TajweedRuleGroup, TajweedRuleMeta, UnitKey, VerseUnit,
};

use super::{FfiLineAlignment, FfiNavigationCommand, tajweed_rule_id};

pub(crate) fn usize_to_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}

/// Color-family grouping for canonical Tajweed & Silah rules (`constants/tajweedColors.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiTajweedRuleGroup {
    NecessaryProlongation,
    ObligatoryProlongation,
    PermissibleProlongation,
    NormalProlongation,
    Ghunnah,
    Qalqalah,
    Tafkhim,
    Silent,
    Silah,
}

impl From<TajweedRuleGroup> for FfiTajweedRuleGroup {
    fn from(g: TajweedRuleGroup) -> Self {
        match g {
            TajweedRuleGroup::NecessaryProlongation => Self::NecessaryProlongation,
            TajweedRuleGroup::ObligatoryProlongation => Self::ObligatoryProlongation,
            TajweedRuleGroup::PermissibleProlongation => Self::PermissibleProlongation,
            TajweedRuleGroup::NormalProlongation => Self::NormalProlongation,
            TajweedRuleGroup::Ghunnah => Self::Ghunnah,
            TajweedRuleGroup::Qalqalah => Self::Qalqalah,
            TajweedRuleGroup::Tafkhim => Self::Tafkhim,
            TajweedRuleGroup::Silent => Self::Silent,
            TajweedRuleGroup::Silah => Self::Silah,
        }
    }
}

/// Static metadata for one of the 21 canonical rules (20 Hafs Tajweed rules + `silah` `#8A4FFF`).
///
/// UI resolves rule keys/names once from `tajweed_rule_definitions()` using `FfiTajweedSpan.rule_id`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTajweedRuleMeta {
    pub rule_id: u8,
    pub key: String,
    pub color_hex: String,
    pub color_argb: u32,
    pub group: FfiTajweedRuleGroup,
    pub hafs_only: bool,
    pub name_en: String,
    pub name_arabic: String,
}

impl FfiTajweedRuleMeta {
    pub(crate) fn from_static(rule_id: u8, meta: &TajweedRuleMeta) -> Self {
        Self {
            rule_id,
            key: meta.key.to_owned(),
            color_hex: meta.color_hex.to_owned(),
            color_argb: meta.color_argb,
            group: meta.group.into(),
            hafs_only: meta.hafs_only,
            name_en: meta.name_en.to_owned(),
            name_arabic: meta.name_arabic.to_owned(),
        }
    }
}

/// Returns all 21 canonical rule definitions (`0..20` Hafs-only Tajweed + `20` `silah`).
pub(crate) fn canonical_tajweed_rule_definitions() -> Vec<FfiTajweedRuleMeta> {
    TAJWEED_RULE_DEFINITIONS
        .iter()
        .enumerate()
        .map(|(idx, meta)| FfiTajweedRuleMeta::from_static(idx as u8, meta))
        .collect()
}

/// Slim per-line Tajweed color span (`FFI_SPEC.md` §1.2 — zero per-span string allocations).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiTajweedSpan {
    /// Index into `tajweed_rule_definitions()` (`0..=19` Hafs rules, `20` = `silah`).
    pub rule_id: u8,
    pub color_argb: u32,
    pub start_char: u32,
    pub end_char: u32,
}

impl FfiTajweedSpan {
    pub(crate) fn try_from_span(s: TajweedSpan) -> Option<Self> {
        let rule_id = tajweed_rule_id(s.rule)?;
        Some(Self {
            rule_id,
            color_argb: s.color_argb,
            start_char: usize_to_u32(s.start_char),
            end_char: usize_to_u32(s.end_char),
        })
    }
}

pub(crate) fn convert_tajweed_spans(spans: Vec<TajweedSpan>) -> Vec<FfiTajweedSpan> {
    spans
        .into_iter()
        .filter_map(FfiTajweedSpan::try_from_span)
        .collect()
}

/// Rewayah-native verse unit coordinate (`"S:A"` in the rewayah's own numbering).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiUnitKey {
    pub surah: u16,
    pub ayah: u16,
}

/// A navigation command whose typed verse numbers were read in a rewayah's own numbering.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahNavigationCommand {
    /// A verse command carries the Hafs key that the page and the highlight take.
    pub command: FfiNavigationCommand,
    /// That verse in the rewayah's own numbering, for the result row. `None` for a command that
    /// names no verse.
    #[uniffi(default = None)]
    pub rewayah_verse: Option<FfiUnitKey>,
}

impl From<UnitKey> for FfiUnitKey {
    fn from(k: UnitKey) -> Self {
        Self {
            surah: k.surah,
            ayah: k.ayah,
        }
    }
}

/// One verse of a rewayah in the rewayah's own numbering (`RewayahVerseUnits`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiVerseUnit {
    pub rewayah: RewayahId,
    pub surah: u16,
    pub ayah: u16,
    pub key: String,
    pub index: u32,
    pub first_word_id: u32,
    pub last_word_id: u32,
    pub hafs_keys: Vec<String>,
    pub anchor_key: String,
}

impl FfiVerseUnit {
    pub(crate) fn from_unit(unit: &VerseUnit, anchor_key: String) -> Self {
        Self {
            rewayah: unit.rewayah,
            surah: unit.surah,
            ayah: unit.ayah,
            key: unit.key.clone(),
            index: usize_to_u32(unit.index),
            first_word_id: unit.first_word_id,
            last_word_id: unit.last_word_id,
            hafs_keys: unit.hafs_keys.clone(),
            anchor_key,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLineTajweedSpans {
    pub line_number: u8,
    pub spans: Vec<FfiTajweedSpan>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAllahNameSpan {
    pub start_byte: u32,
    pub end_byte: u32,
    pub start_char: u32,
    pub end_char: u32,
}

impl From<AllahNameSpan> for FfiAllahNameSpan {
    fn from(s: AllahNameSpan) -> Self {
        Self {
            start_byte: usize_to_u32(s.start_byte),
            end_byte: usize_to_u32(s.end_byte),
            start_char: usize_to_u32(s.start_char),
            end_char: usize_to_u32(s.end_char),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiPositionedGlyph {
    pub glyph_id: u16,
    pub cluster: u32,
    pub x_advance: f32,
    pub y_advance: f32,
    pub x_offset: f32,
    pub y_offset: f32,
    pub x: f32,
    pub y: f32,
    pub word_id: Option<u32>,
}

impl From<&PositionedGlyph> for FfiPositionedGlyph {
    fn from(g: &PositionedGlyph) -> Self {
        Self {
            glyph_id: g.glyph_id,
            cluster: g.cluster,
            x_advance: g.x_advance,
            y_advance: g.y_advance,
            x_offset: g.x_offset,
            y_offset: g.y_offset,
            x: g.x,
            y: g.y,
            word_id: g.word_id,
        }
    }
}

impl From<PositionedGlyph> for FfiPositionedGlyph {
    fn from(g: PositionedGlyph) -> Self {
        Self::from(&g)
    }
}

/// Slim Kashida justification metrics (`FFI_SPEC.md` §1.2 — zero per-char feature strings).
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiKashidaStretchMetrics {
    pub desired_width: f32,
    pub natural_width: f32,
    pub justified_width: f32,
    pub font_size_ratio: f32,
    pub simple_space_width: f32,
    pub aya_space_width: f32,
    pub simple_spacing_em: f32,
    pub aya_spacing_em: f32,
    pub line_width_ratio: f32,
    pub kashida_expansions_applied: u16,
}

impl From<&KashidaStretchMetrics> for FfiKashidaStretchMetrics {
    fn from(k: &KashidaStretchMetrics) -> Self {
        Self {
            desired_width: k.desired_width,
            natural_width: k.natural_width,
            justified_width: k.justified_width,
            font_size_ratio: k.font_size_ratio,
            simple_space_width: k.simple_space_width,
            aya_space_width: k.aya_space_width,
            simple_spacing_em: k.simple_spacing_em,
            aya_spacing_em: k.aya_spacing_em,
            line_width_ratio: k.line_width_ratio,
            kashida_expansions_applied: k.kashida_expansions_applied,
        }
    }
}

impl From<KashidaStretchMetrics> for FfiKashidaStretchMetrics {
    fn from(k: KashidaStretchMetrics) -> Self {
        Self::from(&k)
    }
}

/// Slim shaped word run referencing its contiguous slice `(glyph_start, glyph_len)` inside
/// `FfiShapedLine.glyphs` (eliminates duplicate glyph serialization across FFI).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShapedWordRun {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub text: String,
    pub is_ayah_end: bool,
    pub x: f32,
    pub width: f32,
    pub glyph_start: u32,
    pub glyph_len: u16,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShapedLine {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub alignment: FfiLineAlignment,
    pub surah_number: Option<u16>,
    pub is_shaped: bool,
    pub text: String,
    pub font_family: Option<String>,
    pub font_size: f32,
    pub effective_font_size: f32,
    pub ascent: f32,
    pub descent: f32,
    pub x_offset: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
    pub basm_feature_enabled: bool,
    pub stretch: FfiKashidaStretchMetrics,
    pub words: Vec<FfiShapedWordRun>,
    pub glyphs: Vec<FfiPositionedGlyph>,
    pub tajweed_spans: Vec<FfiTajweedSpan>,
    /// Marks that `font_family` has no glyph for, positioned like `glyphs`. Their ids belong to
    /// `fallback_font_family`: draw them after `glyphs`, in that font, at `effective_font_size`.
    /// Leaving them out drops Quranic marks from IndoPak pages.
    #[uniffi(default = [])]
    pub fallback_glyphs: Vec<FfiPositionedGlyph>,
    /// The font of `fallback_glyphs`; `None` when there are none.
    #[uniffi(default = None)]
    pub fallback_font_family: Option<String>,
}

impl FfiShapedLine {
    pub(crate) fn from_shaped(line: &ShapedLine, tajweed_spans: Vec<FfiTajweedSpan>) -> Self {
        // Compute contiguous `[start, end]` glyph slice per `word_id` in a single O(glyphs) pass.
        let mut word_glyph_ranges: HashMap<u32, (u32, u32)> =
            HashMap::with_capacity(line.words.len());
        for (idx, g) in line.glyphs.iter().enumerate() {
            if let Some(wid) = g.word_id {
                let pos = usize_to_u32(idx);
                word_glyph_ranges
                    .entry(wid)
                    .and_modify(|(_, end)| *end = pos)
                    .or_insert((pos, pos));
            }
        }

        let words = line
            .words
            .iter()
            .map(|w| {
                let (glyph_start, glyph_len) = match word_glyph_ranges.get(&w.word_id) {
                    Some(&(start, end)) => {
                        let len = end.saturating_sub(start).saturating_add(1);
                        (start, len.min(u16::MAX as u32) as u16)
                    }
                    None => (0, 0),
                };
                FfiShapedWordRun {
                    word_id: w.word_id,
                    verse_key: w.verse_key,
                    position: w.position,
                    text: w.text.clone(),
                    is_ayah_end: w.is_ayah_end,
                    x: w.x,
                    width: w.width,
                    glyph_start,
                    glyph_len,
                }
            })
            .collect();

        Self {
            line_number: line.line_number,
            line_type: line.line_type,
            alignment: line.alignment.into(),
            surah_number: line.surah_number,
            is_shaped: line.is_shaped,
            text: line.text.clone(),
            font_family: line.font_family.clone(),
            font_size: line.font_size,
            effective_font_size: line.effective_font_size,
            ascent: line.ascent,
            descent: line.descent,
            x_offset: line.x_offset,
            y: line.y,
            width: line.width,
            height: line.height,
            basm_feature_enabled: line.basm_feature_enabled,
            stretch: (&line.stretch).into(),
            words,
            glyphs: line.glyphs.iter().map(Into::into).collect(),
            tajweed_spans,
            fallback_glyphs: line.fallback_glyphs.iter().map(Into::into).collect(),
            fallback_font_family: line.fallback_font_family.clone(),
        }
    }
}

/// Slim shaped Mushaf page payload (`FFI_SPEC.md` §1.2 — zero duplicate geometry or glyph arrays).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShapedPage {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub is_shaped: bool,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub lines: Vec<FfiShapedLine>,
}

impl FfiShapedPage {
    pub(crate) fn from_shaped(
        page: &ShapedPage,
        tajweed_by_line: &HashMap<u8, Vec<FfiTajweedSpan>>,
    ) -> Self {
        let lines = page
            .lines
            .iter()
            .map(|l| {
                let spans = tajweed_by_line
                    .get(&l.line_number)
                    .cloned()
                    .unwrap_or_default();
                FfiShapedLine::from_shaped(l, spans)
            })
            .collect();
        Self {
            page_number: page.page_number,
            script: page.script,
            rewayah: page.rewayah,
            is_shaped: page.is_shaped,
            viewport_width: page.viewport_width,
            viewport_height: page.viewport_height,
            lines,
        }
    }
}

/// One of the 4 Allah/Rabb highlight color options (`constants/mushafAllahHighlight.ts`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAllahNameHighlightOption {
    pub key: String,
    pub label: String,
    pub light_hex: String,
    pub dark_hex: String,
    pub light_argb: u32,
    pub dark_argb: u32,
}

impl From<&AllahNameHighlightOption> for FfiAllahNameHighlightOption {
    fn from(o: &AllahNameHighlightOption) -> Self {
        let key = match o.id {
            bayaan_mushaf::AllahNameColor::Gold => "gold",
            bayaan_mushaf::AllahNameColor::Emerald => "emerald",
            bayaan_mushaf::AllahNameColor::Blue => "blue",
            bayaan_mushaf::AllahNameColor::Rose => "rose",
        };
        Self {
            key: key.to_owned(),
            label: o.label.to_owned(),
            light_hex: o.light_hex.to_owned(),
            dark_hex: o.dark_hex.to_owned(),
            light_argb: o.light_argb,
            dark_argb: o.dark_argb,
        }
    }
}

/// Per-line Allah/Rabb name spans paired with the resolved light/dark highlight hex color.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLineAllahNameSpans {
    pub line_number: u8,
    pub color_hex: String,
    pub spans: Vec<FfiAllahNameSpan>,
}
