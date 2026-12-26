// @ai-generated
//! `PracticeEngine` takes: what counts as recited, opening phrases, pauses and the verdict.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::identify::IdentifyIndex;
use bayaan_hifz::practice::{
    PracticeEngine, PracticeOutcome, PracticeSummary, PracticeTarget, PracticeUpdate,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, id_of};

const REF_MINI: &[u8] = include_bytes!("fixtures/ref-mini.json");
const ISTIADHA: &str = "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم";

struct Take {
    reference: Arc<ReferenceIndex>,
    engine: PracticeEngine,
    updates: Vec<PracticeUpdate>,
}

impl Take {
    fn new(from: (u16, u16), to: (u16, u16)) -> Self {
        Self::with(REF_MINI, from, to)
    }

    fn with(bytes: &[u8], from: (u16, u16), to: (u16, u16)) -> Self {
        let reference = Arc::new(ReferenceIndex::from_json_bytes(bytes).expect("load reference"));
        let index = Arc::new(IdentifyIndex::build(&reference));
        let engine = PracticeEngine::new(
            Arc::clone(&reference),
            index,
            PracticeTarget {
                from: Some(from),
                to: Some(to),
                ..PracticeTarget::default()
            },
        )
        .expect("start practice");
        Self {
            reference,
            engine,
            updates: Vec::new(),
        }
    }

    fn words(&self, surah: u16, ayah: u16) -> Vec<Vec<u8>> {
        let (first, end) = self
            .reference
            .ayah_word_range(surah, ayah)
            .expect("ayah exists");
        (first..end)
            .map(|w| self.reference.primary_form(w).to_vec())
            .collect()
    }

    fn ayah(&self, surah: u16, ayah: u16) -> Vec<u8> {
        self.words(surah, ayah).concat()
    }

    fn say(&mut self, tokens: &[u8]) {
        for chunk in logits(tokens).chunks(VOCAB_SIZE * 8) {
            let update = self.engine.push_ctc_logits(chunk);
            self.updates.push(update);
        }
    }

    /// Speech followed by enough silence for the VAD to report a pause.
    fn pause(&mut self) {
        let _ = self.engine.push_pcm(&vec![0i16; SAMPLE_RATE * 2 / 5]);
        let tone: Vec<i16> = (0..SAMPLE_RATE * 4 / 5)
            .map(|i| {
                let t = i as f32 / SAMPLE_RATE as f32;
                let wave = 0.25 * (std::f32::consts::TAU * 240.0 * t).sin()
                    + 0.10 * (std::f32::consts::TAU * 720.0 * t).sin();
                (wave * 32_767.0) as i16
            })
            .collect();
        let _ = self.engine.push_pcm(&tone);
        for _ in 0..30 {
            let _ = self.engine.push_pcm(&vec![0i16; SAMPLE_RATE / 10]);
        }
        let update = self.engine.push_ctc_logits(&[]);
        self.updates.push(update);
    }

    fn matches(&self) -> Vec<(u16, u16)> {
        self.updates
            .iter()
            .flat_map(|u| u.verse_matches.iter().map(|&(s, a, _)| (s, a)))
            .collect()
    }

    fn live_flags(&self) -> Vec<String> {
        self.updates
            .iter()
            .flat_map(|u| u.new_flags.iter().map(|f| f.key.clone()))
            .collect()
    }

    fn completed(&self) -> bool {
        self.updates.iter().any(|u| u.completed_grace_started)
    }

    fn finish(&mut self) -> PracticeSummary {
        self.engine.finish()
    }
}

fn logits(tokens: &[u8]) -> Vec<f32> {
    let mut seq = vec![BLANK; 2];
    for &t in tokens {
        seq.extend([t, t, BLANK]);
    }
    seq.extend([BLANK; 2]);
    let mut out = vec![-12.0f32; seq.len() * VOCAB_SIZE];
    for (frame, &tok) in seq.iter().enumerate() {
        out[frame * VOCAB_SIZE + usize::from(tok)] = -0.02;
    }
    out
}

fn ids(text: &str) -> Vec<u8> {
    text.chars().filter_map(id_of).collect()
}

fn keys(summary: &PracticeSummary) -> Vec<String> {
    summary.flags.iter().map(|f| f.key.clone()).collect()
}

fn recited(summary: &PracticeSummary) -> Vec<(u16, u16)> {
    summary.recited.iter().map(|&(s, a, _)| (s, a)).collect()
}

#[test]
fn whole_ayah_completes_the_take_once() {
    let mut take = Take::new((1, 7), (1, 7));
    let toks = take.ayah(1, 7);
    take.say(&toks);
    assert!(take.completed(), "the last ayah must start the grace stop");
    assert_eq!(take.matches(), vec![(1, 7)]);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
}

#[test]
fn opening_words_alone_are_not_the_ayah() {
    for (ayah, said) in [((1, 7), 3), ((1, 2), 2)] {
        let mut take = Take::new(ayah, ayah);
        let toks = take.words(ayah.0, ayah.1)[..said].concat();
        take.say(&toks);
        assert!(!take.completed());
        assert!(take.matches().is_empty());
        let summary = take.finish();
        assert_eq!(summary.outcome, PracticeOutcome::Partial, "{summary:?}");
        assert!(recited(&summary).is_empty(), "{summary:?}");
    }
}

#[test]
fn partly_read_earlier_ayah_is_not_a_skipped_ayah() {
    let mut take = Take::new((1, 2), (1, 4));
    let mut toks = take.words(1, 2)[..2].concat();
    toks.extend(take.ayah(1, 3));
    toks.extend(take.ayah(1, 4));
    take.say(&toks);
    let summary = take.finish();
    assert!(
        !keys(&summary).contains(&"skippedAyah:1:2:0".to_owned()),
        "{summary:?}"
    );
}

#[test]
fn opening_phrases_before_the_ayah_are_not_flagged() {
    for target in [(112, 1), (2, 5), (1, 2), (1, 4)] {
        for opening in ["basmala", "istiadha", "both"] {
            let mut take = Take::new(target, target);
            let mut toks = Vec::new();
            if opening != "basmala" {
                toks.extend(ids(ISTIADHA));
            }
            if opening != "istiadha" {
                toks.extend(take.ayah(1, 1));
            }
            toks.extend(take.ayah(target.0, target.1));
            take.say(&toks);
            let summary = take.finish();
            assert!(take.live_flags().is_empty(), "{opening} {target:?}");
            assert_eq!(
                summary.outcome,
                PracticeOutcome::Clean,
                "{opening} {target:?}: {summary:?}"
            );
        }
    }
}

#[test]
fn basmala_followed_by_a_pause_is_not_flagged() {
    let mut take = Take::new((112, 1), (112, 1));
    let basmala = take.ayah(1, 1);
    take.say(&basmala);
    take.pause();
    let toks = take.ayah(112, 1);
    take.say(&toks);
    let summary = take.finish();
    assert!(take.live_flags().is_empty());
    assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
}

#[test]
fn basmala_is_part_of_a_passage_that_opens_with_it() {
    for istiadha in [false, true] {
        let mut take = Take::new((1, 1), (1, 1));
        let mut toks = if istiadha { ids(ISTIADHA) } else { Vec::new() };
        toks.extend(take.ayah(1, 1));
        take.say(&toks);
        assert!(take.completed());
        let summary = take.finish();
        assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
    }
}

#[test]
fn wrong_last_word_settled_by_a_pause_is_flagged() {
    let mut take = Take::new((112, 1), (112, 1));
    let mut toks = take.words(112, 1)[..3].concat();
    toks.extend(take.words(112, 2)[1].clone());
    take.say(&toks);
    take.pause();
    let key = "differentWord:112:1:3".to_owned();
    assert_eq!(take.live_flags(), vec![key.clone()]);
    assert!(take.completed(), "a settled last word ends the ayah");
    assert_eq!(take.matches(), vec![(112, 1)]);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Flagged, "{summary:?}");
    assert_eq!(keys(&summary), vec![key]);
}

#[test]
fn a_repeated_word_is_not_flagged() {
    let mut take = Take::new((2, 5), (2, 5));
    let words = take.words(2, 5);
    let mut toks = words[..3].concat();
    toks.extend(words[2..].concat());
    take.say(&toks);
    let summary = take.finish();
    assert!(take.live_flags().is_empty(), "{:?}", take.live_flags());
    assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
}

#[test]
fn an_unrelated_ayah_is_the_other_verdict() {
    let mut take = Take::new((1, 2), (1, 2));
    let toks = take.ayah(112, 1);
    take.say(&toks);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Other, "{summary:?}");
    assert!(summary.flags.is_empty());
    assert_eq!(recited(&summary), vec![(112, 1)]);
}

#[test]
fn turning_into_another_ayah_part_way_is_a_similar_ayah() {
    let mut take = Take::new((2, 4), (2, 4));
    let mut toks = take.words(2, 4)[..5].concat();
    toks.extend(take.ayah(114, 1));
    take.say(&toks);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Flagged, "{summary:?}");
    assert!(
        keys(&summary).contains(&"similarAyah:2:4:0".to_owned()),
        "{summary:?}"
    );
}

#[test]
fn retry_forgets_a_held_opening() {
    let mut take = Take::new((112, 1), (112, 1));
    let held = take.ayah(1, 1)[..8].to_vec();
    take.say(&held);
    let _ = take.engine.retry_attempt();
    let toks = take.ayah(112, 1);
    take.say(&toks);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
}

#[test]
fn a_lead_in_before_the_passage_is_not_a_similar_ayah() {
    let mut take = Take::new((1, 3), (1, 4));
    let mut toks = take.ayah(1, 2);
    toks.extend(take.ayah(1, 3));
    take.say(&toks);
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Partial, "{summary:?}");
}

#[test]
fn a_clipped_opening_phrase_is_still_held_back() {
    let mut take = Take::new((112, 1), (112, 1));
    let mut toks = ids(ISTIADHA)[1..].to_vec();
    toks.extend(take.ayah(112, 1));
    take.say(&toks);
    assert!(take.live_flags().is_empty(), "{:?}", take.live_flags());
    assert_eq!(take.finish().outcome, PracticeOutcome::Clean);
}

#[test]
fn a_skipped_ayah_read_afterwards_is_not_flagged() {
    let mut take = Take::new((1, 2), (1, 4));
    for ayah in [2, 4, 2, 3, 4] {
        let toks = take.ayah(1, ayah);
        take.say(&toks);
        take.pause();
    }
    assert!(take.live_flags().contains(&"skippedAyah:1:3:0".to_owned()));
    let summary = take.finish();
    assert_eq!(summary.outcome, PracticeOutcome::Clean, "{summary:?}");
}

#[test]
fn wording_shared_with_an_expected_ayah_is_not_another_ayah() {
    // A second copy of 2:3 ahead of the passage, which the identifier places the reading on.
    let mut json: serde_json::Value = serde_json::from_slice(REF_MINI).expect("fixture json");
    let ayahs = json["ayahs"].as_array_mut().expect("ayahs");
    let at = ayahs.iter().position(|a| a["s"] == 2).expect("surah 2");
    let mut twin = ayahs[at + 2].clone();
    twin["a"] = 0.into();
    ayahs.insert(at, twin);
    // The inventory has to be read before the ayahs.
    let bytes = format!(
        r#"{{"inventory":{},"ayahs":{}}}"#,
        json["inventory"], json["ayahs"]
    );
    let mut take = Take::with(bytes.as_bytes(), (2, 2), (2, 4));
    let toks = take.ayah(2, 3);
    take.say(&toks);
    let summary = take.finish();
    assert_eq!(keys(&summary), vec!["skippedAyah:2:2:0"], "{summary:?}");
}
