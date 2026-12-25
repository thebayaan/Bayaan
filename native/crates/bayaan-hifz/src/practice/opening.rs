//! Holding back the isti'adha and basmala said before the passage.

use super::*;
use crate::ctc::DecodedToken;
use crate::identify::{PHRASE_MAX_COST, align_prefix_phrase, istiadha_forms, opens_phrase};
use crate::reference::ReferenceIndex;
use crate::tokens::WORD_BOUNDARY;

/// What moved the passage forward.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Step {
    Speech,
    Pause,
    End,
}

/// The isti'adha and basmala are said before a passage but are not part of it: the take's first
/// sounds are held back until they have grown past both (`engine.js::expectedStart`).
#[derive(Debug)]
pub(super) struct Opening {
    /// Spellings of each phrase not heard yet.
    phrases: Vec<Vec<Vec<u8>>>,
    passage: Vec<u8>,
    held: Vec<DecodedToken>,
    over: bool,
}

impl Opening {
    pub(super) fn new(reference: &ReferenceIndex, from: (u16, u16), first: u32, end: u32) -> Self {
        let mut phrases = vec![istiadha_forms().to_vec()];
        // A passage that opens with the Basmala keeps it.
        if from != (1, 1)
            && let Some((b0, b1)) = reference.ayah_word_range(1, 1)
        {
            let basmala = (b0..b1).flat_map(|g| reference.primary_form(g).iter().copied());
            phrases.push(vec![basmala.collect()]);
        }
        Self {
            phrases,
            passage: (first..end)
                .flat_map(|g| reference.primary_form(g).iter().copied())
                .take(OPENING_PASSAGE_PHONEMES)
                .collect(),
            held: Vec::new(),
            over: false,
        }
    }

    /// Takes newly decoded tokens and returns those that can belong to the passage.
    pub(super) fn pass(&mut self, tokens: &[DecodedToken], step: Step) -> Vec<DecodedToken> {
        if self.over {
            return tokens.to_vec();
        }
        for &t in tokens {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = self.held.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            self.held.push(t);
        }
        while !self.held.is_empty() {
            let ids: Vec<u8> = self.held.iter().map(|t| t.id).collect();
            // Too few sounds to tell, and the first of a phrase are often clipped.
            if ids.len() < 4 && step == Step::Speech {
                return Vec::new();
            }
            let fit = |text: &[u8]| {
                align_prefix_phrase(&ids, text, PHRASE_MAX_COST).map_or(f32::INFINITY, |f| f.0)
            };
            let growing = self.phrases.iter().flatten().any(|phrase| {
                if ids.len() < 4 {
                    phrase.starts_with(&ids)
                } else {
                    opens_phrase(phrase, &ids, PHRASE_MAX_COST) && fit(phrase) <= fit(&self.passage)
                }
            });
            if growing && step == Step::Speech {
                return Vec::new();
            }
            let as_passage = fit(&self.passage);
            let said = self
                .phrases
                .iter()
                .enumerate()
                .flat_map(|(i, forms)| forms.iter().map(move |phrase| (i, phrase)))
                .filter_map(|(i, phrase)| {
                    align_prefix_phrase(phrase, &ids, PHRASE_MAX_COST).map(|f| (i, f))
                })
                .filter(|&(_, (cost, _))| cost <= as_passage)
                .min_by(|a, b| a.1.0.total_cmp(&b.1.0));
            if let Some((i, (_, end))) = said {
                self.phrases.remove(i);
                // A passage that opens with the phrase's last sound (م after الرحيم) shares one
                // decoded token with it: leave that token to the passage.
                let shared = end > 0
                    && self.passage.first() == Some(&ids[end - 1])
                    && ids
                        .get(end)
                        .is_some_and(|id| self.passage.first() != Some(id));
                self.held.drain(..end - usize::from(shared));
                continue;
            }
            // Part of a phrase: a pause may not end it, and the end of the take drops it.
            if growing {
                if step == Step::End {
                    self.held.clear();
                }
                return Vec::new();
            }
            self.over = true;
            return std::mem::take(&mut self.held);
        }
        Vec::new()
    }
}
