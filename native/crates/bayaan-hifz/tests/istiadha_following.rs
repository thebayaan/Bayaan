// @ai-generated
//! The isti'adha said while following marks and moves nothing, and verses that hold parts of it
//! are followed.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::HifzPipeline;
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::identify::IdentifyIndex;
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, id_of};

const REF: &[u8] = include_bytes!("fixtures/ref-identify.json");

const ISTIADHA: [&str; 2] = [
    "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم",
    "ءaعUذuبiلAهiسaمIعiلعaلIمiمiنaشaيطAنiرaجIم",
];

type Ayah = (u16, u16);

fn reference() -> Arc<ReferenceIndex> {
    Arc::new(ReferenceIndex::from_json_bytes(REF).expect("fixture"))
}

fn phonemes(reference: &ReferenceIndex, from: Ayah, to: Ayah) -> Vec<u8> {
    let (first, end) = reference.passage_range(from, to).expect("passage");
    (first..end)
        .flat_map(|w| reference.primary_form(w).iter().copied())
        .collect()
}

fn text(phrase: &str) -> Vec<u8> {
    phrase.chars().filter_map(id_of).collect()
}

fn following(reference: &Arc<ReferenceIndex>, from: Ayah, to: Ayah) -> HifzPipeline {
    HifzPipeline::new_follow_v1(
        Arc::clone(reference),
        from,
        to,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("passage")
}

fn free(reference: &Arc<ReferenceIndex>) -> HifzPipeline {
    HifzPipeline::new_free_follow_v1(
        Arc::clone(reference),
        Arc::new(IdentifyIndex::build(reference)),
        None,
        Vec::new(),
        true,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
}

/// Feeds `ids` a few sounds at a time, as the model does.
fn say(pipe: &mut HifzPipeline, ids: &[u8]) {
    for chunk in ids.chunks(4) {
        let mut logits = Vec::new();
        for &id in chunk {
            for token in [id, BLANK] {
                let mut row = vec![-12.0f32; VOCAB_SIZE];
                row[usize::from(token)] = -0.01;
                logits.extend(row);
            }
        }
        let _ = pipe.push_ctc_logits(&logits);
    }
}

fn pause(pipe: &mut HifzPipeline) {
    let speech: Vec<i16> = (0..SAMPLE_RATE)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            (8_000.0 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()) as i16
        })
        .collect();
    let _ = pipe.push_pcm(&speech);
    let _ = pipe.push_pcm(&vec![0; SAMPLE_RATE * 2]);
}

/// Every word of `from..=to` read, and nothing marked.
fn assert_all_read(pipe: &mut HifzPipeline, reference: &ReferenceIndex, from: Ayah, to: Ayah) {
    let summary = pipe.finish().summary;
    let (first, end) = reference.passage_range(from, to).expect("passage");
    assert_eq!(pipe.active_marks(), [], "{from:?}");
    assert_eq!(summary.correct, end - first, "{from:?} {summary:?}");
}

#[test]
fn an_istiadha_between_two_ayat_marks_and_moves_nothing() {
    let reference = reference();
    for istiadha in ISTIADHA {
        for mut pipe in [following(&reference, (2, 1), (2, 5)), free(&reference)] {
            say(&mut pipe, &phonemes(&reference, (2, 1), (2, 3)));
            let words = pipe.snapshot();

            say(&mut pipe, &text(istiadha));

            assert_eq!(pipe.snapshot(), words);
            assert_eq!(pipe.active_marks(), []);
            say(&mut pipe, &phonemes(&reference, (2, 4), (2, 5)));
            assert_all_read(&mut pipe, &reference, (2, 1), (2, 5));
        }
    }
}

#[test]
fn a_pause_inside_the_istiadha_does_not_mark_it() {
    let reference = reference();
    let mut pipe = following(&reference, (2, 1), (2, 5));
    say(&mut pipe, &phonemes(&reference, (2, 1), (2, 3)));
    let istiadha = text(ISTIADHA[0]);
    say(&mut pipe, &istiadha[..14]);
    pause(&mut pipe);
    say(&mut pipe, &istiadha[14..]);
    say(&mut pipe, &phonemes(&reference, (2, 4), (2, 5)));
    assert_all_read(&mut pipe, &reference, (2, 1), (2, 5));
}

#[test]
fn verses_holding_its_words_are_followed_with_and_without_it() {
    let reference = reference();
    for (from, to) in [
        ((2, 67), (2, 68)),
        ((16, 98), (16, 99)),
        ((23, 98), (23, 99)),
    ] {
        for before in ["", ISTIADHA[0], ISTIADHA[1]] {
            let mut pipe = following(&reference, from, to);
            say(&mut pipe, &text(before));
            say(&mut pipe, &phonemes(&reference, from, to));
            assert_all_read(&mut pipe, &reference, from, to);
        }
    }
}

#[test]
fn a_free_take_opening_with_the_istiadha_places_nothing_on_it() {
    let reference = reference();
    for istiadha in ISTIADHA {
        let mut pipe = free(&reference);
        say(&mut pipe, &text(istiadha));
        assert!(!pipe.is_locked(), "{:?}", pipe.locked_ayah());
        assert_eq!(pipe.revealed_through(), None);
        say(&mut pipe, &phonemes(&reference, (2, 1), (2, 3)));
        assert_eq!(pipe.locked_ayah(), Some((2, 1)));
        assert_all_read(&mut pipe, &reference, (2, 1), (2, 3));
    }
}

#[test]
fn a_verse_broken_off_among_its_words_is_still_heard() {
    let reference = reference();
    let mut pipe = following(&reference, (2, 67), (2, 68));
    let ayah = phonemes(&reference, (2, 67), (2, 67));
    // Up to the end of `أَعُوذُ بِٱللَّهِ`, then silence.
    let (first, _) = reference.ayah_word_range(2, 67).expect("2:67");
    let heard: usize = (first..first + 16)
        .map(|w| reference.primary_form(w).len())
        .sum();
    say(&mut pipe, &ayah[..heard]);
    pause(&mut pipe);
    for word in [14, 15] {
        assert_eq!(pipe.snapshot()[word].status, WordStatus::Revealed);
    }
    assert_eq!(pipe.active_marks(), []);
}
