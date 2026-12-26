//! When the ranked places are clear enough to commit to one.

use super::*;
use crate::reference::ReferenceIndex;

/// Confidence lead that amounts to the required edits over `heard` phonemes.
pub(super) fn commit_margin(heard: usize) -> f32 {
    let heard = heard.max(1) as f32;
    (COMMIT_EDITS_SCALE / heard).max(COMMIT_MIN_EDITS) / heard
}

/// Whether the best of `ranked` beats every rival by the commit margin for `heard` phonemes.
/// Identical ayat and spans that put the reciter in the same ayah are not rivals.
pub(super) fn is_separated(
    reference: &ReferenceIndex,
    ranked: &[VerifiedSpan],
    heard: usize,
) -> bool {
    let Some(best) = ranked.first() else {
        return false;
    };
    let margin = commit_margin(heard);
    let twins = reference.identical_ayat_of(best.surah, best.ayah);
    ranked
        .iter()
        .skip(1)
        .take_while(|c| best.tie_score - c.tie_score < margin)
        .all(|c| {
            (c.surah, c.ayah) == (best.surah, best.ayah)
                || c.active() == best.active()
                || twins.contains(&(c.surah, c.ayah))
        })
}

/// The ayah of `ranked` that was recited from its first word to its last. At the end of a take it
/// stands before the ayat that merely contain these words, but not when another whole ayah of
/// other wording fits as well.
pub(super) fn whole_ayah(
    reference: &ReferenceIndex,
    ranked: &[VerifiedSpan],
    heard: usize,
) -> Option<usize> {
    let edit = 1.0 / heard.max(1) as f32;
    let top = ranked.first()?.confidence;
    // Confidence less the phonemes of the ayah that were not heard: "wa" before the same words.
    let fit = |b: &VerifiedSpan| {
        let unheard = b.active_total_len.saturating_sub(b.active_len);
        let is_whole = b.confidence >= WHOLE_AYAH_CONFIDENCE.max(top - commit_margin(heard))
            && b.active() == (b.surah, b.ayah)
            && unheard <= 2
            && b.matched_indices.first() == Some(&0)
            && b.matched_indices.last().copied() == b.total_words.checked_sub(1);
        is_whole.then_some(b.confidence - unheard as f32 * edit)
    };
    let mut best: Option<(usize, f32)> = None;
    for (i, span) in ranked.iter().enumerate() {
        if let Some(f) = fit(span)
            && best.is_none_or(|(_, b)| f > b)
        {
            best = Some((i, f));
        }
    }
    let (found, best_fit) = best?;
    let twins = reference.identical_ayat_of(ranked[found].surah, ranked[found].ayah);
    ranked
        .iter()
        .enumerate()
        .filter(|&(i, b)| i != found && !twins.contains(&(b.surah, b.ayah)))
        .filter_map(|(_, b)| fit(b))
        .all(|f| best_fit - f >= edit * 0.5)
        .then_some(found)
}

/// Whether `span` starts where a surah does after its Basmala.
pub(super) fn opens_surah(span: &VerifiedSpan) -> bool {
    span.start_ref <= 2 && (span.ayah == 1 || (span.surah == 1 && span.ayah == 2))
}
