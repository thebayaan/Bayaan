//! The isti'adha said while following. It is not part of the passage, so its sounds are kept from
//! the aligner. Verses hold parts of it (`2:67`, `16:98`, `23:97`): only the whole phrase is
//! dropped, and sounds that stop being one go on to the aligner.

use crate::aligner::Aligner;
use crate::ctc::DecodedToken;
use crate::identify::{PHRASE_MAX_COST, align_prefix_phrase, align_suffix_phrase, istiadha_forms};
use crate::reference::ReferenceIndex;
use crate::tokens::{WORD_BOUNDARY, id_of};

/// Most that sounds still being said may differ from a text they open, per phoneme.
const OPENING_MAX_COST: f32 = 0.25;
/// Held sounds from this many on are left out at a pause, to be finished after it.
const UNFINISHED_MIN_TOKENS: usize = 8;
/// Words either side of the expected one that the sounds may instead be the start of.
const NEAR_WORDS: usize = 4;
/// Sounds before a whole isti'adha that can be taken for its start.
const MAX_STRAY_TOKENS: usize = 6;

#[derive(Debug, Default)]
pub(crate) struct IstiadhaFilter {
    /// Sounds that may be the isti'adha, not yet given to the aligner.
    held: Vec<DecodedToken>,
}

impl IstiadhaFilter {
    /// Takes newly decoded tokens and returns those the aligner is to hear now.
    pub(crate) fn push(
        &mut self,
        tokens: &[DecodedToken],
        reference: &ReferenceIndex,
        aligner: &Aligner,
    ) -> Vec<DecodedToken> {
        for &t in tokens.iter().filter(|t| t.id != WORD_BOUNDARY) {
            match self.held.last_mut() {
                Some(last)
                    if last.id == t.id && t.start_frame.saturating_sub(last.end_frame) <= 3 =>
                {
                    last.end_frame = t.end_frame;
                    last.conf = last.conf.max(t.conf);
                }
                _ => self.held.push(t),
            }
        }
        let ids = self.ids();
        let forms = istiadha_forms();
        let mut out = Vec::new();
        let mut from = 0;
        while let Some((start, len)) = find_whole_phrase(&forms, &ids[from..]) {
            out.extend_from_slice(&self.held[from..from + start]);
            from += start + len;
        }
        let at = (from..ids.len())
            .find(|&at| {
                let tail = &ids[at..];
                phrase_cost(&forms, tail).is_some_and(|cost| {
                    passage_cost(tail, reference, aligner).is_none_or(|text| cost <= text)
                })
            })
            .unwrap_or(ids.len());
        out.extend_from_slice(&self.held[from..at]);
        self.held.drain(..at);
        out
    }

    /// At a pause or the end of the take: returns the held tokens, unless they are a long enough
    /// start of the isti'adha that fits it better than the passage.
    pub(crate) fn release(
        &mut self,
        reference: &ReferenceIndex,
        aligner: &Aligner,
    ) -> Vec<DecodedToken> {
        let ids = self.ids();
        let unfinished = ids.len() >= UNFINISHED_MIN_TOKENS
            && phrase_cost(&istiadha_forms(), &ids).is_some_and(|cost| {
                passage_cost(&ids, reference, aligner).is_none_or(|text| cost < text)
            });
        if unfinished { Vec::new() } else { self.take() }
    }

    /// Everything held, for a caller that hears it some other way.
    pub(crate) fn take(&mut self) -> Vec<DecodedToken> {
        std::mem::take(&mut self.held)
    }

    fn ids(&self) -> Vec<u8> {
        self.held.iter().map(|t| t.id).collect()
    }
}

/// Whether `heard` may be an isti'adha still being said, so no place is to be found for it yet.
pub(crate) fn is_being_said(heard: &[u8]) -> bool {
    phrase_cost(&istiadha_forms(), heard).is_some()
}

/// Per-phoneme cost of `heard` as the opening of `text`. A few sounds must match exactly.
fn opening_cost(heard: &[u8], text: &[u8], max_cost: f32) -> Option<f32> {
    if heard.len() < 4 {
        text.starts_with(heard).then_some(0.0)
    } else {
        align_prefix_phrase(heard, text, max_cost).map(|(cost, _)| cost)
    }
}

/// How `heard` fits as an isti'adha still being said.
fn phrase_cost(forms: &[Vec<u8>], heard: &[u8]) -> Option<f32> {
    forms
        .iter()
        // From the opening hamza: without it `فاستعذ` (`16:98`) reads much like the phrase.
        .filter(|form| heard.first() == form.first() && heard.len() <= form.len() + 2)
        .filter_map(|form| opening_cost(heard, form, OPENING_MAX_COST))
        .min_by(f32::total_cmp)
}

/// How `heard` fits as the passage's own text, from a word near the expected one.
fn passage_cost(heard: &[u8], reference: &ReferenceIndex, aligner: &Aligner) -> Option<f32> {
    let (cursor, count) = (aligner.cursor(), aligner.word_count());
    (cursor.saturating_sub(NEAR_WORDS)..count.min(cursor + NEAR_WORDS + 1))
        .filter_map(|from| {
            let mut text = Vec::new();
            for word in from..count {
                let global = aligner.first_global() + word as u32;
                text.extend_from_slice(reference.primary_form(global));
                if text.len() >= heard.len() * 2 {
                    break;
                }
            }
            opening_cost(heard, &text, f32::MAX)
        })
        .min_by(f32::total_cmp)
}

/// The first whole isti'adha in `heard`, as `(start, length)`.
fn find_whole_phrase(forms: &[Vec<u8>], heard: &[u8]) -> Option<(usize, usize)> {
    let at = |start: usize| {
        let tail = &heard[start..];
        forms
            .iter()
            .filter_map(|form| whole_phrase_at_start(form, tail))
            .min_by(|a, b| a.0.total_cmp(&b.0))
    };
    let first = (0..heard.len()).find(|&start| at(start).is_some())?;
    // Sounds just before it can pass for part of it: take the start that fits best.
    (first..heard.len().min(first + MAX_STRAY_TOKENS))
        .filter_map(|start| at(start).map(|(cost, len)| (cost, start, len)))
        .min_by(|a, b| a.0.total_cmp(&b.0))
        .map(|(_, start, len)| (start, len))
}

/// `(cost per phoneme, tokens)` of a whole `form` at the start of `heard`.
fn whole_phrase_at_start(form: &[u8], heard: &[u8]) -> Option<(f32, usize)> {
    // The first word must be there: the rest of the phrase alone is `16:98`.
    if heard.first() != form.first() {
        return None;
    }
    opening_cost(heard.get(..6)?, form, OPENING_MAX_COST)?;
    let (cost, end) = align_prefix_phrase(form, heard, PHRASE_MAX_COST)?;
    // Said to its end: the closing `م` is the last sound so far, or speech has followed.
    let finished = end < heard.len() || heard.last() == form.last();
    let ending = form.get(form.len().saturating_sub(5)..)?;
    align_suffix_phrase(ending, heard.get(..end)?, OPENING_MAX_COST).filter(|_| finished)?;
    // The kasra of a reader who joins the next words on.
    Some((
        cost,
        end + usize::from(heard.get(end).copied() == id_of('i')),
    ))
}
