//! Word outcomes and page-turn tests.

use super::*;

// @ai-start
fn places(words: &[WordState]) -> Vec<(u16, u16, u16)> {
    words
        .iter()
        .map(|w| (w.surah, w.ayah, w.word_in_ayah))
        .collect()
}

#[test]
fn word_outcomes_keep_the_words_a_rolled_window_left_behind() {
    let bytes = synthetic_long_corpus_json(2, 72, 4);
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(&bytes).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let _ = say(&mut pipe, &passage(&ref_idx, (2, 1), (2, 72)));
    let _ = pipe.finish();
    let live = pipe.snapshot();
    assert!(live[0].ayah > 1, "the window rolled");

    let words = pipe.take_word_outcomes();

    assert_eq!(words.len(), 72 * 4);
    assert!(places(&words).is_sorted());
    for w in &words {
        assert_eq!(w.status, WordStatus::Revealed, "{w:?}");
        let on_page = live
            .iter()
            .find(|l| (l.ayah, l.word_in_ayah) == (w.ayah, w.word_in_ayah));
        assert_eq!(w.index, on_page.map_or(u32::MAX, |l| l.index), "{w:?}");
    }
}

#[test]
fn word_outcomes_span_passages_and_leave_out_unread_and_peeked_words() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
    let _ = say(&mut pipe, &basmala(&ref_idx));
    let _ = say(&mut pipe, &nas(&ref_idx));
    // Shows the first word of 114:3, which is never read.
    let _ = pipe.peek_next_word();

    let words = pipe.take_word_outcomes();

    let count = |from, to| {
        let (a, b) = ref_idx.passage_range(from, to).expect("range");
        (b - a) as usize
    };
    assert_eq!(
        words.len(),
        count((112, 1), (112, 4)) + count((114, 1), (114, 2))
    );
    assert!(places(&words).is_sorted());
    for w in &words {
        let slipped = (w.surah, w.ayah, w.word_in_ayah) == (112, 3, 1);
        assert_eq!(w.status == WordStatus::Mistake, slipped, "{w:?}");
        if w.surah == 112 {
            assert_eq!(w.index, u32::MAX);
        } else {
            assert_eq!(
                w.index,
                passage_index(&pipe, w.surah, w.ayah, w.word_in_ayah)
            );
        }
    }
}

#[test]
fn word_outcomes_follow_a_dismissal_and_are_empty_without_checking() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
    let _ = pipe.dismiss_mistake_with_kind(passage_index(&pipe, 112, 3, 1), false);
    let words = pipe.take_word_outcomes();
    assert!(!words.is_empty());
    assert!(words.iter().all(|w| w.status == WordStatus::Revealed));

    let mut unchecked = HifzPipeline::new_follow_v1_with_checking(
        Arc::clone(&ref_idx),
        (112, 1),
        (112, 4),
        true,
        false,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("passage");
    let _ = say(&mut unchecked, &ikhlas(&ref_idx, false));
    assert!(unchecked.summary().attempted > 0);
    assert!(unchecked.take_word_outcomes().is_empty());
}

#[test]
fn a_page_turn_moves_the_first_peek_and_nothing_locked() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    pipe.set_page_hint(Some((112, 1)), vec![(112, 1)]);
    let _ = pipe.peek_next_word();
    let shown = pipe.revealed_through().expect("peeked");
    assert_eq!((shown.surah, shown.ayah, shown.position), (112, 1, 1));
    assert!(!pipe.is_locked());

    let _ = say(&mut pipe, &nas(&ref_idx));
    assert!(pipe.is_locked());
    let (snapshot, shown) = (pipe.snapshot(), pipe.revealed_through());
    pipe.set_page_hint(None, vec![(1, 1)]);
    assert_eq!(pipe.snapshot(), snapshot);
    assert_eq!(pipe.revealed_through(), shown);
    assert_eq!(pipe.locked_ayah(), Some((114, 1)));

    // While the next place is looked for, the peek goes on from what is shown.
    let _ = say(&mut pipe, &basmala(&ref_idx));
    assert!(!pipe.is_locked());
    let _ = pipe.peek_next_word();
    assert!(pipe.revealed_through() > shown);

    let mut fixed = second_look_pipe(&ref_idx, (1, 3));
    fixed.set_page_hint(Some((112, 1)), vec![(112, 1)]);
    let _ = fixed.peek_next_word();
    assert_eq!(fixed.revealed_through().map(|r| r.surah), Some(1));
}
// @ai-end
