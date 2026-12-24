// @ai-generated
//! "Which Ayah?" acquisition and following over clean phoneme streams.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_hifz::identify::{
    AyahIdentifyEngine, IdentifyConfig, IdentifyIndex, IdentifyStatus, IdentifySummary,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, WORD_BOUNDARY, id_of};

/// `ref-mini.json` plus the `ref-v3.json` rows of the look-alike passages, in Mushaf order.
const REF: &[u8] = include_bytes!("fixtures/ref-identify.json");

const ISTIADHA: &str = "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم";
/// The wording that names As-Sami' Al-'Alim after Allah.
const LONG_ISTIADHA: &str = "ءaعUذuبiلAهiسaمIعiلعaلIمiمiنaشaيطAنiرaجIم";

type Ayah = (u16, u16);

struct Harness {
    reference: Arc<ReferenceIndex>,
    index: Arc<IdentifyIndex>,
}

struct Heard {
    /// Distinct `current` values in the order they were shown.
    path: Vec<Ayah>,
    summary: IdentifySummary,
}

impl Heard {
    fn recited(&self) -> Vec<Ayah> {
        self.summary
            .recited_ayat
            .iter()
            .map(|r| (r.0, r.1))
            .collect()
    }
}

fn logits(tokens: &[u8]) -> Vec<f32> {
    let seq: Vec<u8> = tokens.iter().flat_map(|&t| [t, t, BLANK]).collect();
    let mut out = vec![-12.0f32; seq.len() * VOCAB_SIZE];
    for (frame, &t) in seq.iter().enumerate() {
        out[frame * VOCAB_SIZE + usize::from(t)] = -0.02;
    }
    out
}

fn phrase(text: &str) -> Vec<u8> {
    text.chars()
        .filter_map(id_of)
        .filter(|&t| t != WORD_BOUNDARY)
        .collect()
}

impl Harness {
    fn new() -> Self {
        let reference = Arc::new(ReferenceIndex::from_json_bytes(REF).expect("fixture"));
        let index = Arc::new(IdentifyIndex::build(&reference));
        Self { reference, index }
    }

    fn phonemes(&self, ayat: &[Ayah]) -> Vec<u8> {
        let mut out = Vec::new();
        for &(surah, ayah) in ayat {
            let (first, end) = self
                .reference
                .ayah_word_range(surah, ayah)
                .expect("ayah in fixture");
            for word in first..end {
                out.extend_from_slice(self.reference.primary_form(word));
            }
        }
        out
    }

    fn engine(&self) -> AyahIdentifyEngine {
        AyahIdentifyEngine::new(
            Arc::clone(&self.reference),
            Arc::clone(&self.index),
            IdentifyConfig::default(),
        )
    }

    fn hear_in(&self, tokens: &[u8], chunk: usize) -> Heard {
        let mut engine = self.engine();
        let mut path: Vec<Ayah> = Vec::new();
        for part in tokens.chunks(chunk) {
            let current = engine.push_ctc_logits(&logits(part)).current;
            if let Some(current) = current
                && path.last() != Some(&current)
            {
                path.push(current);
            }
        }
        let summary = engine.finish();
        if let Some(current) = summary.current
            && path.last() != Some(&current)
        {
            path.push(current);
        }
        Heard { path, summary }
    }

    fn hear(&self, tokens: &[u8]) -> Heard {
        self.hear_in(tokens, 4)
    }
}

fn surah(number: u16, ayat: std::ops::RangeInclusive<u16>) -> Vec<Ayah> {
    ayat.map(|a| (number, a)).collect()
}

#[test]
fn istiadha_is_not_placed_as_quran_text() {
    let h = Harness::new();
    let heard = h.hear(&[phrase(ISTIADHA), h.phonemes(&[(112, 1), (112, 2)])].concat());
    assert_eq!(heard.summary.matched, Some((112, 1)));
    assert!(heard.path.iter().all(|a| a.0 == 112), "{:?}", heard.path);
    assert!(heard.recited().iter().all(|a| a.0 == 112));

    for len in [14, phrase(ISTIADHA).len()] {
        let alone = h.hear(&phrase(ISTIADHA)[..len]);
        assert_eq!(alone.summary.matched, None, "{len} phonemes");
        assert!(alone.path.is_empty() && alone.recited().is_empty());
    }
}

#[test]
fn longer_istiadha_is_not_placed_as_quran_text() {
    let h = Harness::new();
    let long = phrase(LONG_ISTIADHA);
    let opening = h.hear(&[long.clone(), h.phonemes(&[(112, 1), (112, 2)])].concat());
    assert!(
        opening.path.iter().all(|a| a.0 == 112),
        "{:?}",
        opening.path
    );
    assert!(opening.recited().iter().all(|a| a.0 == 112));
    assert_eq!(h.hear(&long).summary.matched, None);

    let between = h.hear(
        &[
            h.phonemes(&surah(107, 1..=7)),
            long,
            h.phonemes(&surah(108, 1..=3)),
        ]
        .concat(),
    );
    let want = [surah(107, 1..=7), surah(108, 1..=3)].concat();
    assert_eq!(between.path, want);
    assert_eq!(between.recited(), want);
}

#[test]
fn ayat_worded_like_the_istiadha_still_lock_from_their_own_words() {
    let h = Harness::new();
    for ayah in [(16, 98), (23, 98)] {
        assert_eq!(h.hear(&h.phonemes(&[ayah])).summary.matched, Some(ayah));
    }
}

#[test]
fn shared_opening_waits_for_a_distinguishing_word() {
    let h = Harness::new();
    let tokens = h.phonemes(&[(2, 153)]);
    // The words "ya ayyuha allatheena amanoo", which 2:104 opens with too.
    let (first, _) = h.reference.ayah_word_range(2, 153).expect("2:153");
    let shared: usize = (first..first + 3)
        .map(|w| h.reference.primary_form(w).len())
        .sum();
    let mut engine = h.engine();
    let early = engine.push_ctc_logits(&logits(&tokens[..shared]));
    assert_eq!(early.matched, None);
    assert!(!early.verse_candidates.is_empty());

    let heard = h.hear(&tokens);
    assert_eq!(heard.summary.matched, Some((2, 153)));
    assert_eq!(heard.path, [(2, 153)]);
    assert_eq!(heard.recited(), [(2, 153)]);
}

#[test]
fn following_never_steps_back_across_an_ayah_end() {
    let h = Harness::new();
    let fatihah = h.hear(&h.phonemes(&surah(1, 1..=7)));
    assert_eq!(fatihah.path, surah(1, 2..=7));
    assert_eq!(fatihah.recited(), surah(1, 1..=7));

    let yasin = h.hear(&h.phonemes(&[(36, 15), (36, 16)]));
    assert_eq!(yasin.path, [(36, 15), (36, 16)]);
}

#[test]
fn an_ayah_over_before_the_first_placement_is_logged() {
    let h = Harness::new();
    let heard = h.hear(&h.phonemes(&[(36, 1), (36, 2)]));
    assert_eq!(heard.summary.matched, Some((36, 1)));
    assert_eq!(heard.recited(), [(36, 1), (36, 2)]);
}

#[test]
fn look_alike_phrase_elsewhere_does_not_pull_following_away() {
    let h = Harness::new();
    let passage = surah(26, 31..=34);
    let heard = h.hear(&h.phonemes(&passage));
    assert_eq!(heard.path, passage);
    assert_eq!(heard.recited(), passage);
}

#[test]
fn following_still_moves_to_a_distant_surah() {
    let h = Harness::new();
    let heard = h.hear(&h.phonemes(&[surah(112, 1..=4), surah(2, 2..=5)].concat()));
    assert_eq!(heard.path.last(), Some(&(2, 5)), "{:?}", heard.path);
    assert!(heard.recited().contains(&(2, 3)));
}

#[test]
fn basmala_between_surahs_is_not_placed_or_logged() {
    let h = Harness::new();
    let tokens = [
        h.phonemes(&surah(107, 1..=7)),
        h.phonemes(&[(1, 1)]),
        h.phonemes(&surah(108, 1..=3)),
    ]
    .concat();
    let want = [surah(107, 1..=7), surah(108, 1..=3)].concat();
    let heard = h.hear(&tokens);
    assert_eq!(heard.path, want);
    assert_eq!(heard.recited(), want);
}

#[test]
fn one_large_push_follows_like_many_small_ones() {
    let h = Harness::new();
    let tokens = h.phonemes(&surah(107, 1..=7));
    let mut engine = h.engine();
    engine.push_ctc_logits(&logits(&tokens));
    let summary = engine.finish();
    assert_eq!(summary.current, Some((107, 7)));
    let recited: Vec<Ayah> = summary.recited_ayat.iter().map(|r| (r.0, r.1)).collect();
    assert_eq!(recited, h.hear(&tokens).recited());
}

#[test]
fn a_whole_ayah_recited_alone_is_named_when_the_take_ends() {
    let h = Harness::new();
    // Other ayat contain these words: 10:10 and 40:65 end with 1:2, and 37:182 puts "wa" before it.
    for ayah in [(1, 2), (37, 182), (36, 1), (55, 1), (103, 1)] {
        let tokens = h.phonemes(&[ayah]);
        assert_eq!(h.hear(&tokens).summary.matched, Some(ayah));
    }
    let tokens = h.phonemes(&[(1, 2)]);
    assert_eq!(h.engine().push_ctc_logits(&logits(&tokens)).matched, None);
}

#[test]
fn a_whole_ayah_is_named_at_the_timeout_too() {
    let h = Harness::new();
    let config = IdentifyConfig {
        timeout_ms: 0,
        ..IdentifyConfig::default()
    };
    let mut engine = AyahIdentifyEngine::new(h.reference.clone(), h.index.clone(), config);
    let update = engine.push_ctc_logits(&logits(&h.phonemes(&[(1, 2)])));
    assert_eq!(update.matched, Some((1, 2)));
    assert_eq!(update.status, IdentifyStatus::Found);
}

#[test]
fn part_of_an_ayah_is_not_named_when_the_take_ends() {
    let h = Harness::new();
    // "ya ayyuha allatheena amanoo" opens many ayat and is none by itself.
    let (first, _) = h.reference.ayah_word_range(2, 153).expect("2:153");
    let opening: Vec<u8> = (first..first + 3)
        .flat_map(|w| h.reference.primary_form(w).to_vec())
        .collect();
    assert_eq!(h.hear(&opening).summary.matched, None);
}
