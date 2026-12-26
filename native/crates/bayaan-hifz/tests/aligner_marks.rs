// @ai-generated
//! Which words the aligner marks, on the committed reference fixture.

use std::sync::Arc;

use bayaan_hifz::aligner::{Aligner, AlignerConfig, MistakeKind, WordStatus};
use bayaan_hifz::ctc::DecodedToken;
use bayaan_hifz::reference::ReferenceIndex;

const REFERENCE: &[u8] = include_bytes!("fixtures/ref-identify.json");

fn reference() -> Arc<ReferenceIndex> {
    Arc::new(ReferenceIndex::from_json_bytes(REFERENCE).expect("fixture"))
}

/// An aligner over the ayat `from` to `to` and the global index of its first word.
fn passage(
    r: &Arc<ReferenceIndex>,
    from: (u16, u16),
    to: (u16, u16),
    cfg: AlignerConfig,
) -> (Aligner, u32) {
    let (s, e) = r.passage_range(from, to).expect("range");
    (Aligner::new(Arc::clone(r), s, e, cfg), s)
}

/// Phonemes of the passage words `words`, read in connected speech.
fn speak(r: &ReferenceIndex, first: u32, words: std::ops::Range<u32>) -> Vec<u8> {
    words
        .flat_map(|w| r.primary_form(first + w).iter().copied())
        .collect()
}

/// Feeds `ids` in small chunks and finishes the take.
fn recite(a: &mut Aligner, ids: &[u8]) {
    let mut out = Vec::new();
    let mut frame = 0;
    for chunk in ids.chunks(5) {
        let tokens: Vec<DecodedToken> = chunk
            .iter()
            .map(|&id| {
                frame += 2;
                DecodedToken {
                    id,
                    start_frame: frame,
                    end_frame: frame,
                    conf: 0.95,
                }
            })
            .collect();
        a.push_tokens(&tokens, &mut out);
    }
    a.finish(&mut out);
}

fn marked(a: &Aligner) -> Vec<u32> {
    a.mistakes()
        .iter()
        .filter(|m| !m.resolved)
        .map(|m| m.index)
        .collect()
}

#[test]
fn pausing_on_huwa_or_hiya_marks_nothing() {
    let r = reference();
    let huwa = r.primary_form(r.passage_range((112, 1), (112, 1)).expect("112:1").0 + 1);
    let paused: Vec<u32> = (0..r.word_count() as u32)
        .filter(|&g| {
            let form = r.primary_form(g);
            // "huwa" and "hiya": four sounds from h to a.
            form.len() == huwa.len() && form[0] == huwa[0] && form[3] == huwa[3]
        })
        .collect();
    assert!(paused.len() >= 9, "{paused:?}");
    for g in paused {
        let at = r.word_ref(g).expect("word");
        for hold_for_judge in [false, true] {
            let cfg = AlignerConfig {
                hold_for_judge,
                ..AlignerConfig::default()
            };
            let ayah = (at.surah, at.ayah);
            let (mut a, s) = passage(&r, ayah, ayah, cfg);
            let mut ids = speak(&r, s, 0..g - s);
            ids.extend(r.forms(g).nth(1).expect("pausal form"));
            recite(&mut a, &ids);
            let held = a.held();
            assert!(
                marked(&a).is_empty() && held.is_empty(),
                "{}:{} word {}: {:?} {held:?}",
                at.surah,
                at.ayah,
                at.word_in_ayah,
                marked(&a)
            );
        }
    }
}

#[test]
fn a_word_read_before_left_out_words_is_not_marked() {
    let r = reference();
    for left_out in 1..=3 {
        for resume in left_out + 1..=18 {
            let (mut a, s) = passage(&r, (2, 1), (2, 5), AlignerConfig::default());
            let gap = resume - left_out;
            let mut ids = speak(&r, s, 0..gap);
            ids.extend(speak(&r, s, resume..36));
            recite(&mut a, &ids);
            // A mark for added words sits before a word and says nothing about it.
            let before: Vec<u32> = a
                .mistakes()
                .iter()
                .filter(|m| m.index < gap && m.kind != MistakeKind::Added)
                .map(|m| m.index)
                .collect();
            assert!(
                before.is_empty(),
                "left out {gap}..{resume}: marked {before:?}"
            );
        }
    }
}

#[test]
fn leaving_out_a_word_or_a_few_marks_only_those() {
    let r = reference();
    for (from, to, gap) in [
        ((112, 1), (112, 4), 4..5),
        ((114, 1), (114, 6), 6..7),
        ((1, 1), (1, 7), 9..13),
    ] {
        let (mut a, s) = passage(&r, from, to, AlignerConfig::default());
        let words = a.word_count() as u32;
        let mut ids = speak(&r, s, 0..gap.start);
        ids.extend(speak(&r, s, gap.end..words));
        recite(&mut a, &ids);
        assert_eq!(marked(&a), gap.collect::<Vec<_>>(), "{from:?}");
    }
}

#[test]
fn the_cursor_moves_past_a_word_held_for_the_judge() {
    let r = reference();
    let judged = AlignerConfig {
        hold_for_judge: true,
        ..AlignerConfig::default()
    };
    let (mut a, s) = passage(&r, (2, 1), (2, 5), judged);
    // Another word in place of word 5.
    let mut ids = speak(&r, s, 0..5);
    ids.extend(speak(&r, s, 10..11));
    ids.extend(speak(&r, s, 6..12));
    recite(&mut a, &ids);
    assert_eq!(a.held(), [(5, MistakeKind::Wrong)]);
    assert_eq!(a.cursor(), 12);
}

#[test]
fn a_word_broken_off_at_the_stop_is_not_marked() {
    let r = reference();
    let (_, s) = passage(&r, (2, 1), (2, 5), AlignerConfig::default());
    for word in 3..20 {
        let form = r.primary_form(s + word);
        for heard in 1..form.len().saturating_sub(1) {
            let (mut a, _) = passage(&r, (2, 1), (2, 5), AlignerConfig::default());
            let mut ids = speak(&r, s, 0..word);
            ids.extend(&form[..heard]);
            recite(&mut a, &ids);
            assert!(
                marked(&a).is_empty(),
                "word {word}, {heard} sounds: {:?}",
                marked(&a)
            );
        }
    }
    // Another word as the last one is still marked.
    let (mut a, _) = passage(&r, (2, 1), (2, 5), AlignerConfig::default());
    let mut ids = speak(&r, s, 0..5);
    ids.extend(speak(&r, s, 10..11));
    recite(&mut a, &ids);
    assert_eq!(marked(&a), [5]);
}

#[test]
fn reading_the_passage_again_after_its_last_word_is_followed() {
    let r = reference();
    let (mut a, s) = passage(&r, (112, 1), (112, 4), AlignerConfig::default());
    let words = a.word_count() as u32;
    // Word 4 left out the first time.
    let mut ids = speak(&r, s, 0..4);
    ids.extend(speak(&r, s, 5..words));
    recite(&mut a, &ids);
    assert_eq!(marked(&a), [4]);
    recite(&mut a, &speak(&r, s, 0..words));
    assert!(marked(&a).is_empty(), "{:?}", marked(&a));
    assert!((0..words as usize).all(|w| a.status(w) == WordStatus::Revealed));
}

#[test]
fn every_word_of_skipped_whole_ayat_is_marked() {
    let r = reference();
    // 2:1 is one word; 2:2 to 2:4 hold 27.
    let (mut a, s) = passage(&r, (2, 1), (2, 5), AlignerConfig::default());
    let mut ids = speak(&r, s, 0..1);
    ids.extend(speak(&r, s, 28..36));
    recite(&mut a, &ids);
    assert_eq!(marked(&a), (1..28).collect::<Vec<_>>());
    assert!(a.mistakes().iter().all(|m| m.kind == MistakeKind::Omitted));

    let judged = AlignerConfig {
        hold_for_judge: true,
        ..AlignerConfig::default()
    };
    let (mut a, _) = passage(&r, (2, 1), (2, 5), judged);
    recite(&mut a, &ids);
    let held: Vec<u32> = a.held().iter().map(|h| h.0).collect();
    assert_eq!(held, (1..28).collect::<Vec<_>>());
}

#[test]
fn single_words_of_a_skip_are_marked_up_to_twenty() {
    let r = reference();
    // 2:104 (12 words) and 2:105 (25 words): left after word 2, taken up again in 2:105.
    let (mut a, s) = passage(&r, (2, 104), (2, 105), AlignerConfig::default());
    let mut ids = speak(&r, s, 0..3);
    ids.extend(speak(&r, s, 30..37));
    recite(&mut a, &ids);
    assert_eq!(marked(&a), (3..23).collect::<Vec<_>>());
    assert!((23..30).all(|w| a.status(w) == WordStatus::Pending));
}

#[test]
fn a_long_jump_with_checking_off_shows_nothing_in_between_as_recited() {
    let r = reference();
    let off = AlignerConfig {
        check_mistakes: false,
        ..AlignerConfig::default()
    };
    let (mut a, s) = passage(&r, (2, 1), (2, 5), off);
    let mut ids = speak(&r, s, 0..1);
    ids.extend(speak(&r, s, 28..36));
    recite(&mut a, &ids);
    assert!((1..28).all(|w| a.status(w) == WordStatus::Pending));
}
