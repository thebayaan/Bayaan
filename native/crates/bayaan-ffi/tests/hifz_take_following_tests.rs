// @ai-generated
//! A free take across the boundary: its word outcomes, a page turn, and an isti'adha said while
//! following.

#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_ffi::{FfiHifzEngine, FfiHifzMode, FfiHifzVerseRef, FfiHifzWordStatus};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE, id_of};

const REF_MINI: &[u8] = include_bytes!("../../bayaan-hifz/tests/fixtures/ref-mini.json");

const ISTIADHA: &str = "ءaعUذuبiلAهiمiنaشaيطAنiرaجIم";

fn engine() -> Arc<FfiHifzEngine> {
    FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine")
}

fn phonemes(from: (u16, u16), to: (u16, u16)) -> Vec<u8> {
    let reference = ReferenceIndex::from_json_bytes(REF_MINI).expect("ref");
    let (first, end) = reference.passage_range(from, to).expect("passage");
    (first..end)
        .flat_map(|w| reference.primary_form(w).iter().copied())
        .collect()
}

fn say(engine: &FfiHifzEngine, ids: &[u8]) {
    for chunk in ids.chunks(4) {
        let mut logits = Vec::new();
        for &id in chunk {
            for token in [id, BLANK] {
                let mut row = vec![-12.0f32; VOCAB_SIZE];
                row[usize::from(token)] = -0.01;
                logits.extend(row);
            }
        }
        let frames = (chunk.len() * 2) as u32;
        let bytes = logits.iter().flat_map(|v| v.to_le_bytes()).collect();
        engine
            .feed_ctc_logits_le(bytes, frames, VOCAB_SIZE as u32)
            .expect("feed");
    }
}

fn start_free(engine: &FfiHifzEngine) {
    let page = vec![FfiHifzVerseRef { surah: 1, ayah: 1 }];
    engine
        .start_free_follow_session_v1(Some(1), Some(1), page, true, false, true)
        .expect("free take");
}

#[test]
fn word_states_cover_the_passage_left_behind() {
    let engine = engine();
    start_free(&engine);
    say(&engine, &phonemes((112, 1), (112, 4)));
    say(&engine, &phonemes((1, 1), (1, 1)));
    say(&engine, &phonemes((114, 1), (114, 2)));
    engine.finish_session_le().expect("finish");

    let words = engine.take_word_states().expect("words");

    let surah_words = |surah| words.iter().filter(|w| w.surah == surah).count();
    assert_eq!((surah_words(112), surah_words(114)), (15, 6));
    assert!(
        words
            .iter()
            .all(|w| w.status == FfiHifzWordStatus::Revealed)
    );
    assert!(
        words
            .iter()
            .all(|w| (w.index == u32::MAX) == (w.surah == 112))
    );
}

#[test]
fn a_page_turn_moves_where_the_first_peek_starts() {
    let engine = engine();
    start_free(&engine);
    let page = vec![FfiHifzVerseRef {
        surah: 112,
        ayah: 1,
    }];
    engine
        .set_page_hint(Some(112), Some(1), page)
        .expect("hint");

    engine.peek_next_word().expect("peek");

    let shown = engine
        .revealed_through()
        .expect("follow session")
        .expect("peeked");
    assert_eq!((shown.surah, shown.ayah, shown.position), (112, 1, 1));
}

#[test]
fn a_page_hint_leaves_a_fixed_passage_alone() {
    let engine = engine();
    engine
        .start_session(1, 1, 7, FfiHifzMode::HideAll)
        .expect("start");
    engine
        .set_page_hint(Some(112), Some(1), Vec::new())
        .expect("hint");
    engine.peek_next_word().expect("peek");
    let shown = engine
        .revealed_through()
        .expect("follow session")
        .expect("peeked");
    assert_eq!(shown.surah, 1);
}

#[test]
fn an_istiadha_between_two_ayat_marks_nothing() {
    let engine = engine();
    engine
        .start_follow_session_v1(2, 1, 2, 5, true, false, true)
        .expect("start");
    say(&engine, &phonemes((2, 1), (2, 3)));
    let before = engine.snapshot().expect("snapshot");

    say(
        &engine,
        &ISTIADHA.chars().filter_map(id_of).collect::<Vec<_>>(),
    );

    assert_eq!(engine.snapshot().expect("snapshot"), before);
    say(&engine, &phonemes((2, 4), (2, 5)));
    engine.finish_session_le().expect("finish");
    assert!(engine.active_marks().expect("marks").is_empty());
}
