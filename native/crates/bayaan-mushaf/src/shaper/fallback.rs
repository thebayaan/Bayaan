//! Glyphs the line font lacks: fallback mark models and run splitting.

use ttf_parser::Face as TtfFace;

use super::{MushafFont, ShapedLine};

/// How a mark the line font may lack is laid out (see [`MARK_MODELS`]).
pub(super) struct MarkModel {
    missing: char,
    /// Mark of the same kind that the line font has. It is shaped in place of
    /// `missing`, so the line font's own anchors, stacking and reserved widths
    /// decide where the mark goes.
    model: char,
    /// Width and height of the model's ink above and right of its origin, in 1/1000 em.
    /// Written down because `ttf-parser` cannot read the outlines of this font (CFF2
    /// without a variation store).
    model_ink: (f32, f32),
    /// The mark hangs below its letter: align the tops of the ink, not the bottoms.
    below: bool,
    /// The character takes its own slot in the line instead of sitting on a letter.
    spacing: bool,
    /// Extra displacement from the model's place, in 1/1000 em (`+y` up).
    nudge: (f32, f32),
    /// Lift over a fatha written before the mark, in 1/1000 em, for a model that the
    /// line font anchors to the letter whether or not a fatha is there already.
    lift_over_fatha: f32,
    /// Shift across the line, in 1/1000 em (`+x` right), when the mark is written after one
    /// of the [`HIGH_VOWELS`], on a letter other than [`HAMZA`].
    shift_off_vowel: f32,
    /// For a sign drawn at one height whatever its letter carries: that height, in 1/1000 em
    /// above the baseline. The model then only places it across the line.
    fixed_y: Option<f32>,
}

impl MarkModel {
    const fn above(missing: char, model: char, model_ink: (f32, f32)) -> Self {
        Self {
            missing,
            model,
            model_ink,
            below: false,
            spacing: false,
            nudge: (0.0, 0.0),
            lift_over_fatha: 0.0,
            shift_off_vowel: 0.0,
            fixed_y: None,
        }
    }
}

/// The marks of the Hafs words that `DigitalKhattIndoPak.otf` has no glyph for.
///
/// Every model has the joining type and the bidi class of the character it stands
/// for, so the letters around it join as they would around the character itself.
pub(super) const MARK_MODELS: [MarkModel; 8] = [
    // Small waw: small yeh is the other spacing letter of the same kind.
    MarkModel {
        spacing: true,
        ..MarkModel::above('\u{06E5}', '\u{06E6}', (538.0, 378.0))
    },
    // Waqf sign "qaf-lam-alef maksura", drawn as the React Native app draws it: over the end
    // of its word, without a width. The line font's own waqf signs are no model for it, as
    // each gets a blank slot after the word. The small high rounded zero finds the letter,
    // and 700 is about the height the React Native app gives the sign on page 293. Raised over
    // a tall vowel it would reach into the line above on a tablet's two-page spread. So after a
    // fatha or a damma it moves left instead, off the vowel, as the React Native app shows it.
    // It stays after other marks and bare letters, as over an alef it would reach the next word,
    // and over a hamza, whose vowel is low enough to stay clear.
    MarkModel {
        shift_off_vowel: -200.0,
        fixed_y: Some(700.0),
        ..MarkModel::above('\u{06D7}', '\u{06DF}', (191.0, 230.0))
    },
    // Rectangular zero and filled dot: small high rounded zero. The dot also follows a
    // fatha (12:11), over which the font puts a madda 224 units higher.
    MarkModel::above('\u{06E0}', '\u{06DF}', (191.0, 230.0)),
    MarkModel {
        lift_over_fatha: 224.0,
        ..MarkModel::above('\u{06EC}', '\u{06DF}', (191.0, 230.0))
    },
    // Small high yeh over a tatweel. The font leaves its small high noon
    // unanchored there, and anchors the rounded zero.
    MarkModel::above('\u{06E7}', '\u{06DF}', (191.0, 230.0)),
    // Dot and small seen below: kasra.
    MarkModel {
        below: true,
        ..MarkModel::above('\u{065C}', '\u{0650}', (258.0, 226.0))
    },
    MarkModel {
        below: true,
        ..MarkModel::above('\u{06E3}', '\u{0650}', (258.0, 226.0))
    },
    // Small high waw (17:7 only). The superscript alef opens the seen for it;
    // the waw itself sits beside the damma, right above the stroke.
    MarkModel {
        nudge: (-230.0, -383.0),
        ..MarkModel::above('\u{08F3}', '\u{0670}', (106.0, 283.0))
    },
];

/// Madda, the one mark that stacks on a small waw.
const MADDA: char = '\u{0653}';
pub(super) const FATHA: char = '\u{064E}';
/// Fatha, damma and the two forms of the doubled damma. The doubled fatha is left out: the
/// open one at 7:187 would send the sign onto the next word.
pub(super) const HIGH_VOWELS: [char; 4] = [FATHA, '\u{064F}', '\u{064C}', '\u{08F1}'];
/// The hamza on the line, a low letter.
pub(super) const HAMZA: char = '\u{0621}';

/// A [`MarkModel`] measured for one line font and one fallback font, in the
/// line font's design units (`+y` up).
pub(super) struct MeasuredModel {
    pub(super) missing: char,
    pub(super) model: char,
    pub(super) model_glyph: u32,
    pub(super) madda_glyph: Option<u32>,
    /// Added to the model's advance to reserve the fallback glyph's own width.
    pub(super) advance_delta: i32,
    /// From the model's origin to the fallback glyph's origin.
    pub(super) offset: (i32, i32),
    /// Displacement of a madda that the line font stacked on the model.
    pub(super) madda_shift: (i32, i32),
    pub(super) lift_over_fatha: i32,
    pub(super) shift_off_vowel: i32,
    /// [`MarkModel::fixed_y`] in design units.
    pub(super) fixed_y: Option<i32>,
}

impl MeasuredModel {
    /// Returns `None` when the line font has the character itself, or when either
    /// font cannot supply its part.
    pub(super) fn measure(
        rule: &MarkModel,
        line: &TtfFace<'_>,
        fallback: &TtfFace<'_>,
    ) -> Option<Self> {
        if line.glyph_index(rule.missing).is_some() {
            return None;
        }
        let model_glyph = line.glyph_index(rule.model)?;
        let glyph = fallback.glyph_index(rule.missing)?;
        let ink = fallback.glyph_bounding_box(glyph)?;
        let upem = f32::from(line.units_per_em());
        let scale = upem / f32::from(fallback.units_per_em().max(1));

        let model_center = rule.model_ink.0 * 0.5 * upem / 1000.0;
        let model_top = rule.model_ink.1 * upem / 1000.0;
        let center = (f32::from(ink.x_min) + f32::from(ink.x_max)) * 0.5 * scale;
        let (mut dx, mut dy) = if rule.spacing {
            (0.0, 0.0)
        } else if rule.below {
            (
                model_center - center,
                model_top - f32::from(ink.y_max) * scale,
            )
        } else {
            (model_center - center, -f32::from(ink.y_min) * scale)
        };
        dx += rule.nudge.0 * upem / 1000.0;
        dy += rule.nudge.1 * upem / 1000.0;

        let advance_delta = if rule.spacing {
            f32::from(fallback.glyph_hor_advance(glyph)?) * scale
                - f32::from(line.glyph_hor_advance(model_glyph)?)
        } else {
            0.0
        };
        Some(Self {
            missing: rule.missing,
            model: rule.model,
            model_glyph: u32::from(model_glyph.0),
            madda_glyph: line.glyph_index(MADDA).map(|gid| u32::from(gid.0)),
            advance_delta: advance_delta.round() as i32,
            offset: (dx.round() as i32, dy.round() as i32),
            madda_shift: (
                (center + dx - model_center).round() as i32,
                (f32::from(ink.y_max) * scale + dy - model_top).round() as i32,
            ),
            lift_over_fatha: (rule.lift_over_fatha * upem / 1000.0).round() as i32,
            shift_off_vowel: (rule.shift_off_vowel * upem / 1000.0).round() as i32,
            fixed_y: rule.fixed_y.map(|y| (y * upem / 1000.0).round() as i32),
        })
    }
}

/// One shaped glyph after [`MushafShaperSession::place`], in design units.
pub(super) struct PlacedGlyph {
    /// `0` marks the slot of a character the line font lacks; [`split_fallback_glyphs`]
    /// takes these out of the finished line.
    pub(super) glyph_id: u32,
    pub(super) x_advance: i32,
    pub(super) x_offset: i32,
    pub(super) y_offset: i32,
}

/// Moves the slots of characters the line font lacks from the line's and its words'
/// glyphs to [`ShapedLine::fallback_glyphs`], with the glyph ids of `fallback`.
/// Without a fallback font (or a glyph in it) the slots are dropped.
pub(super) fn split_fallback_glyphs(line: &mut ShapedLine, fallback: Option<&MushafFont>) {
    if line.glyphs.iter().all(|g| g.glyph_id != 0) {
        return;
    }
    for word in &mut line.words {
        word.glyphs.retain(|g| g.glyph_id != 0);
    }
    let (kept, slots): (Vec<_>, Vec<_>) = std::mem::take(&mut line.glyphs)
        .into_iter()
        .partition(|g| g.glyph_id != 0);
    line.glyphs = kept;

    let Some(font) = fallback else {
        return;
    };
    let Ok(face) = TtfFace::parse(&font.bytes, font.face_index) else {
        return;
    };
    let chars: Vec<char> = line.text.chars().collect();
    line.fallback_glyphs = slots
        .into_iter()
        .filter_map(|mut slot| {
            let ch = *chars.get(slot.cluster as usize)?;
            slot.glyph_id = face.glyph_index(ch)?.0;
            Some(slot)
        })
        .collect();
    if !line.fallback_glyphs.is_empty() {
        line.fallback_font_family = Some(font.metrics.family_name.clone());
    }
}
