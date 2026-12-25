//! Tests for `HifzSession`: modes, peeks, the mistake log and the summary.

use super::*;
use crate::aligner::{Aligner, AlignerConfig, MistakeEvent, WordUpdate};
use crate::ctc::DecodedToken;
use crate::marks::{WordMarkKind, WordMarkStatus};

const MINI: &[u8] = include_bytes!("../../tests/fixtures/ref-mini.json");

fn session(mode: HifzMode) -> HifzSession {
    let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
    let (a, b) = r.passage_range((1, 1), (1, 3)).expect("range");
    HifzSession::new(&r, a, b, mode)
}

fn upd(i: u32, s: WordStatus) -> AlignEvent {
    AlignEvent::Word(WordUpdate {
        index: i,
        status: s,
    })
}

#[test]
fn visibility_by_mode() {
    let hide = session(HifzMode::HideAll);
    assert_eq!(hide.visibility(0), WordVisibility::Hidden);
    let blur = session(HifzMode::BlurWords);
    assert_eq!(blur.visibility(3), WordVisibility::Blurred);
    let first = session(HifzMode::FirstWordOnly);
    assert_eq!(first.visibility(0), WordVisibility::Visible);
    assert_eq!(first.visibility(1), WordVisibility::Hidden);
    // First word of ayah 2 (index 4).
    assert_eq!(first.visibility(4), WordVisibility::Visible);
}

#[test]
fn revealed_words_become_visible_and_diffs_are_minimal() {
    let mut s = session(HifzMode::HideAll);
    let mut d = Vec::new();
    s.apply(
        &[upd(0, WordStatus::Revealed), upd(1, WordStatus::Current)],
        100,
        &mut d,
    );
    assert_eq!(d.len(), 2);
    assert_eq!(d[0].visibility, WordVisibility::Visible);
    assert_eq!(d[1].visibility, WordVisibility::Hidden);
    assert_eq!(s.cursor(), 1);
}

#[test]
fn peeks_reveal_and_cost_credit() {
    let mut s = session(HifzMode::HideAll);
    let mut d = Vec::new();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert!(d[0].peeked && d[0].visibility == WordVisibility::Visible);
    // Reader then recites words 0 (peeked) and 1 (clean).
    s.apply(
        &[upd(0, WordStatus::Revealed), upd(1, WordStatus::Revealed)],
        0,
        &mut Vec::new(),
    );
    let sum = s.summary();
    assert_eq!(sum.correct, 1);
    assert_eq!(sum.peeks, 1);
    assert!((sum.accuracy_percent - 75.0).abs() < 0.01, "{sum:?}");
    // Peeking the ayah reveals the remaining words of the cursor ayah only.
    let mut d2 = Vec::new();
    s.peek_next_ayah(&mut d2);
    assert!(d2.iter().all(|w| w.ayah == 1));
}

#[test]
fn progressive_hint_after_stall_and_mode_switch() {
    let mut s = session(HifzMode::ProgressiveReveal);
    let mut d = Vec::new();
    s.tick(1000, &mut d);
    assert!(d.is_empty());
    s.tick(4500, &mut d);
    assert_eq!(d.len(), 1);
    assert_eq!(d[0].visibility, WordVisibility::Visible);
    let mut d2 = Vec::new();
    s.set_mode(HifzMode::BlurWords, &mut d2);
    assert!(d2.iter().any(|w| w.visibility == WordVisibility::Blurred));
    assert_eq!(s.mode(), HifzMode::BlurWords);
}

#[test]
fn mistake_log_summary_and_resolution() {
    let mut s = session(HifzMode::BlurWords);
    let m = MistakeEvent {
        index: 2,
        kind: MistakeKind::Wrong,
        confidence: 0.9,
        start_frame: 0,
        end_frame: 4,
    };
    s.apply(
        &[
            upd(0, WordStatus::Revealed),
            upd(1, WordStatus::Revealed),
            upd(2, WordStatus::Mistake),
            AlignEvent::Mistake(m),
            upd(3, WordStatus::Revealed),
        ],
        0,
        &mut Vec::new(),
    );
    let sum = s.summary();
    assert_eq!((sum.attempted, sum.correct, sum.wrong), (4, 3, 1));
    assert!((sum.accuracy_percent - 75.0).abs() < 0.01);
    assert_eq!(sum.mistake_log.len(), 1);
    assert_eq!(sum.mistake_log[0].word_in_ayah, 2);
    assert_eq!(sum.ayahs[0].mistakes, 1);
    // Duplicate mistake events don't duplicate the log.
    s.apply(&[AlignEvent::Mistake(m)], 0, &mut Vec::new());
    assert_eq!(s.summary().mistake_log.len(), 1);
    // Self-correction.
    s.apply(
        &[
            upd(2, WordStatus::Revealed),
            AlignEvent::Resolved { index: 2 },
        ],
        0,
        &mut Vec::new(),
    );
    let sum = s.summary();
    assert!(sum.mistake_log[0].resolved);
    assert_eq!(sum.wrong, 0);
    assert!((sum.accuracy_percent - 100.0).abs() < 0.01);
}

#[test]
fn restart_resets_later_words() {
    let mut s = session(HifzMode::HideAll);
    s.apply(
        &[
            upd(0, WordStatus::Revealed),
            upd(1, WordStatus::Revealed),
            upd(2, WordStatus::Revealed),
        ],
        0,
        &mut Vec::new(),
    );
    let mut d = Vec::new();
    s.apply(&[AlignEvent::Restart { index: 1 }], 10, &mut d);
    assert_eq!(s.state(2).status, WordStatus::Pending);
    assert_eq!(s.state(0).status, WordStatus::Revealed);
    assert!(d.iter().any(|w| w.index == 2));
}

#[test]
fn dismiss_with_kind_keeps_coexisting_added_and_regular_marks_independent() {
    let mut s = session(HifzMode::HideAll);
    let wrong = MistakeEvent {
        index: 2,
        kind: MistakeKind::Wrong,
        confidence: 0.9,
        start_frame: 10,
        end_frame: 15,
    };
    let added = MistakeEvent {
        index: 2,
        kind: MistakeKind::Added,
        confidence: 0.7,
        start_frame: 8,
        end_frame: 10,
    };
    s.apply(
        &[
            upd(2, WordStatus::Mistake),
            AlignEvent::Mistake(wrong),
            AlignEvent::Mistake(added),
        ],
        500,
        &mut Vec::new(),
    );
    assert_eq!(s.active_marks().len(), 2);

    // Dismiss ONLY `added = true` on word 2 -> regular `Wrong` mark and `Mistake` status stay!
    let mut d1 = Vec::new();
    assert!(s.dismiss_mistake_with_kind(2, true, &mut d1));
    assert!(d1.is_empty(), "dismissing Added must not reveal word 2");
    assert_eq!(s.state(2).status, WordStatus::Mistake);
    let marks_after_added = s.active_marks();
    assert_eq!(marks_after_added.len(), 1);
    assert_eq!(marks_after_added[0].kind, WordMarkKind::Wrong);
    assert_eq!(marks_after_added[0].status, WordMarkStatus::Mistake);
    assert_eq!(s.dismissed_mistakes().len(), 1);
    assert_eq!(s.dismissed_mistakes()[0].kind, MistakeKind::Added);
    assert!(s.dismissed_mistakes()[0].dismissed && !s.dismissed_mistakes()[0].resolved);

    // Dismiss `added = false` on word 2 -> word 2 becomes Revealed and active_marks is empty
    // (NEVER emitted as WordMarkStatus::Corrected!).
    let mut d2 = Vec::new();
    assert!(s.dismiss_mistake_with_kind(2, false, &mut d2));
    assert_eq!(s.state(2).status, WordStatus::Revealed);
    assert!(s.active_marks().is_empty());
    assert!(s.summary().mistake_log.is_empty());
    assert_eq!(s.dismissed_mistakes().len(), 2);
    assert!(
        s.dismissed_mistakes()
            .iter()
            .all(|e| e.dismissed && !e.resolved)
    );
}

// @ai-start
#[test]
fn a_dismissed_word_is_not_marked_again_when_reread() {
    let mut s = session(HifzMode::HideAll);
    let wrong = MistakeEvent {
        index: 2,
        kind: MistakeKind::Wrong,
        confidence: 0.9,
        start_frame: 0,
        end_frame: 4,
    };
    let misheard = [upd(2, WordStatus::Mistake), AlignEvent::Mistake(wrong)];
    s.apply(&misheard, 0, &mut Vec::new());
    assert!(s.dismiss_mistake_with_kind(2, false, &mut Vec::new()));

    s.apply(&[AlignEvent::Restart { index: 0 }], 1, &mut Vec::new());
    s.apply(&misheard, 2, &mut Vec::new());

    assert_eq!(s.state(2).status, WordStatus::Revealed);
    assert_eq!(s.summary().wrong, 0);
    assert!(s.active_marks().is_empty());
}

#[test]
fn a_dismissed_added_word_does_not_hide_a_wrong_word() {
    let mut s = session(HifzMode::HideAll);
    let added = MistakeEvent {
        index: 2,
        kind: MistakeKind::Added,
        confidence: 0.7,
        start_frame: 0,
        end_frame: 4,
    };
    s.apply(&[AlignEvent::Mistake(added)], 0, &mut Vec::new());
    assert!(s.dismiss_mistake_with_kind(2, true, &mut Vec::new()));
    s.apply(&[upd(2, WordStatus::Mistake)], 1, &mut Vec::new());
    assert_eq!(s.state(2).status, WordStatus::Mistake);
}
// @ai-end

// @ai-start
fn wrong(i: u32) -> AlignEvent {
    AlignEvent::Mistake(MistakeEvent {
        index: i,
        kind: MistakeKind::Wrong,
        confidence: 0.9,
        start_frame: 0,
        end_frame: 4,
    })
}

#[test]
fn a_word_misread_again_after_a_correction_has_one_mark() {
    let mut s = session(HifzMode::HideAll);
    let misread = [upd(2, WordStatus::Mistake), wrong(2)];
    s.apply(&misread, 100, &mut Vec::new());
    let reread = [
        upd(2, WordStatus::Revealed),
        AlignEvent::Resolved { index: 2 },
    ];
    s.apply(&reread, 200, &mut Vec::new());
    s.apply(&[AlignEvent::Restart { index: 0 }], 300, &mut Vec::new());
    s.apply(&misread, 300, &mut Vec::new());

    let marks = s.active_marks();
    assert_eq!(marks.len(), 1, "{marks:?}");
    assert_eq!(marks[0].status, WordMarkStatus::Mistake);
    assert_eq!(marks[0].since_ms, 300);
    let log = s.summary().mistake_log;
    assert_eq!(log.len(), 1, "{log:?}");
    assert!(!log[0].resolved);
}

#[test]
fn another_kind_of_mistake_leaves_the_standing_mark_as_it_was() {
    let mut s = session(HifzMode::HideAll);
    s.apply(
        &[upd(2, WordStatus::Mistake), wrong(2)],
        100,
        &mut Vec::new(),
    );
    let omitted = AlignEvent::Mistake(MistakeEvent {
        index: 2,
        kind: MistakeKind::Omitted,
        confidence: 0.9,
        start_frame: 0,
        end_frame: 4,
    });
    s.apply(
        &[upd(2, WordStatus::Skipped), omitted],
        200,
        &mut Vec::new(),
    );
    let marks = s.active_marks();
    assert_eq!(marks.len(), 1, "{marks:?}");
    assert_eq!(
        (marks[0].kind, marks[0].since_ms),
        (WordMarkKind::Wrong, 100)
    );
    assert_eq!(s.summary().mistake_log.len(), 1);
    assert_eq!(s.all_log_entries().len(), 1, "not a new mistake");
}

#[test]
fn a_corrected_word_takes_the_kind_it_is_next_misread_with() {
    let mut s = session(HifzMode::HideAll);
    s.apply(
        &[upd(2, WordStatus::Mistake), wrong(2)],
        100,
        &mut Vec::new(),
    );
    let reread = [
        upd(2, WordStatus::Revealed),
        AlignEvent::Resolved { index: 2 },
    ];
    s.apply(&reread, 200, &mut Vec::new());
    let omitted = AlignEvent::Mistake(MistakeEvent {
        index: 2,
        kind: MistakeKind::Omitted,
        confidence: 0.9,
        start_frame: 0,
        end_frame: 4,
    });
    s.apply(
        &[upd(2, WordStatus::Skipped), omitted],
        300,
        &mut Vec::new(),
    );
    let marks = s.active_marks();
    assert_eq!(marks.len(), 1, "{marks:?}");
    assert_eq!(
        (marks[0].kind, marks[0].status, marks[0].since_ms),
        (WordMarkKind::Missed, WordMarkStatus::Mistake, 300)
    );
}

/// What the aligner sends when the reader goes back from word `upto` to the start.
fn go_back(s: &mut HifzSession, upto: u32) {
    let mut events: Vec<AlignEvent> = (0..upto).map(|i| upd(i, WordStatus::Pending)).collect();
    events.push(upd(0, WordStatus::Current));
    events.push(AlignEvent::Restart { index: 0 });
    s.apply(&events, 100, &mut Vec::new());
}

fn read(s: &mut HifzSession, words: std::ops::Range<u32>) {
    let events: Vec<AlignEvent> = words.map(|i| upd(i, WordStatus::Revealed)).collect();
    s.apply(&events, 0, &mut Vec::new());
}

fn ayahs_of(summary: &SessionSummary) -> Vec<u16> {
    summary.ayahs.iter().map(|a| a.ayah).collect()
}

#[test]
fn repeating_an_earlier_ayah_keeps_the_later_ones_in_the_report() {
    let mut s = session(HifzMode::HideAll);
    read(&mut s, 0..10);
    go_back(&mut s, 10);
    read(&mut s, 0..4);
    let sum = s.summary();
    assert_eq!((sum.attempted, sum.correct), (10, 10));
    assert_eq!(ayahs_of(&sum), [1, 2, 3]);
    assert_eq!(s.state(5).status, WordStatus::Pending);
}

#[test]
fn a_mistake_gone_back_over_stays_in_the_report_until_dismissed() {
    let mut s = session(HifzMode::HideAll);
    read(&mut s, 0..8);
    s.apply(&[upd(8, WordStatus::Mistake), wrong(8)], 0, &mut Vec::new());
    // A bare restart, without the aligner's updates before it.
    s.apply(&[AlignEvent::Restart { index: 0 }], 100, &mut Vec::new());
    assert_eq!((s.summary().attempted, s.summary().wrong), (9, 1));
    assert!(s.dismiss_mistake(8, &mut Vec::new()));
    assert_eq!((s.summary().correct, s.summary().wrong), (9, 0));
}

#[test]
fn a_misread_hinted_word_does_not_end_the_hints() {
    let mut s = session(HifzMode::ProgressiveReveal);
    let mut d = Vec::new();
    s.tick(4500, &mut d);
    assert_eq!(d.len(), 1);
    s.apply(
        &[
            upd(0, WordStatus::Mistake),
            upd(1, WordStatus::Revealed),
            upd(2, WordStatus::Current),
        ],
        5000,
        &mut Vec::new(),
    );
    d.clear();
    s.tick(9500, &mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].index, d[0].visibility), (2, WordVisibility::Visible));
}

#[test]
fn a_skipped_hinted_word_restarts_the_stall_clock() {
    let mut s = session(HifzMode::ProgressiveReveal);
    s.tick(4500, &mut Vec::new());
    s.apply(
        &[upd(0, WordStatus::Skipped), upd(1, WordStatus::Current)],
        20_000,
        &mut Vec::new(),
    );
    let mut d = Vec::new();
    s.tick(21_000, &mut d);
    assert!(d.is_empty(), "{d:?}");
    s.tick(24_000, &mut d);
    assert_eq!(d.len(), 1);
    assert_eq!(d[0].index, 1);
}

#[test]
fn reading_il_shows_the_whole_mushaf_word_of_ilyasin() {
    let r = Arc::new(
        ReferenceIndex::from_json_bytes(crate::marks::tests::SAFFAT.as_bytes()).expect("ref"),
    );
    let mut s = HifzSession::new(&r, 0, 5, HifzMode::HideAll);
    let mut d = Vec::new();
    s.apply(
        &[
            upd(0, WordStatus::Revealed),
            upd(1, WordStatus::Revealed),
            upd(2, WordStatus::Revealed),
        ],
        0,
        &mut d,
    );
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(37, 130, 3)));
    assert!(
        d.iter()
            .any(|w| w.index == 3 && w.visibility == WordVisibility::Visible),
        "{d:?}"
    );

    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.iter().map(|w| w.index).collect::<Vec<_>>(), [4]);
}
// @ai-end

#[test]
fn repeated_peek_next_word_advances_across_words_ayahs_and_clamps_at_passage_end() {
    let mut s = session(HifzMode::HideAll);
    // Passage 1:1..=1:3 has 4 + 4 + 2 = 10 words.
    assert_eq!(s.len(), 10);
    assert_eq!(s.revealed_through(), None);

    let expected: [(u16, u16, u16); 10] = [
        (1, 1, 1),
        (1, 1, 2),
        (1, 1, 3),
        (1, 1, 4),
        (1, 2, 1),
        (1, 2, 2),
        (1, 2, 3),
        (1, 2, 4),
        (1, 3, 1),
        (1, 3, 2),
    ];

    for (step, &(surah, ayah, pos)) in expected.iter().enumerate() {
        let mut d = Vec::new();
        s.peek_next_word(&mut d);
        assert_eq!(
            d.len(),
            1,
            "tap {} should reveal exactly 1 word ({surah}:{ayah}:{pos})",
            step + 1
        );
        assert_eq!(d[0].index, step as u32);
        assert_eq!(d[0].surah, surah);
        assert_eq!(d[0].ayah, ayah);
        assert_eq!(d[0].word_in_ayah, pos - 1);
        assert!(d[0].peeked);
        assert_eq!(d[0].visibility, WordVisibility::Visible);
        assert_eq!(
            s.revealed_through(),
            Some(RevealedThrough::new(surah, ayah, pos))
        );
        assert_eq!(s.summary().peeks, (step + 1) as u32);
    }

    // Passage-end clamping: subsequent peek_next_word and peek_next_ayah are clean no-ops.
    let mut extra_word = Vec::new();
    s.peek_next_word(&mut extra_word);
    assert!(extra_word.is_empty());
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 2)));
    assert_eq!(s.summary().peeks, 10);

    let mut extra_ayah = Vec::new();
    s.peek_next_ayah(&mut extra_ayah);
    assert!(extra_ayah.is_empty());
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 2)));
    assert_eq!(s.summary().peeks, 10);
}

#[test]
fn repeated_peek_next_ayah_advances_across_ayahs_and_clamps_at_passage_end() {
    use crate::marks::WHOLE_AYAH;

    let mut s = session(HifzMode::HideAll);

    // Tap 1: 1:1 (4 words)
    let mut d1 = Vec::new();
    s.peek_next_ayah(&mut d1);
    assert_eq!(d1.len(), 4);
    assert!(d1.iter().all(|w| w.surah == 1 && w.ayah == 1 && w.peeked));
    assert!(d1.iter().all(|w| w.visibility == WordVisibility::Visible));
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 1, WHOLE_AYAH))
    );
    assert_eq!(s.summary().peeks, 1);

    // Tap 2: 1:2 (4 words)
    let mut d2 = Vec::new();
    s.peek_next_ayah(&mut d2);
    assert_eq!(d2.len(), 4);
    assert!(d2.iter().all(|w| w.surah == 1 && w.ayah == 2 && w.peeked));
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
    );
    assert_eq!(s.summary().peeks, 2);

    // Tap 3: 1:3 (2 words)
    let mut d3 = Vec::new();
    s.peek_next_ayah(&mut d3);
    assert_eq!(d3.len(), 2);
    assert!(d3.iter().all(|w| w.surah == 1 && w.ayah == 3 && w.peeked));
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 3, WHOLE_AYAH))
    );
    assert_eq!(s.summary().peeks, 3);

    // Tap 4+: clamped at passage end 1:3
    let mut d4 = Vec::new();
    s.peek_next_ayah(&mut d4);
    assert!(d4.is_empty());
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 3, WHOLE_AYAH))
    );
    assert_eq!(s.summary().peeks, 3);

    let mut d5 = Vec::new();
    s.peek_next_word(&mut d5);
    assert!(d5.is_empty());
    assert_eq!(s.summary().peeks, 3);
}

#[test]
fn interleaved_peek_word_and_peek_ayah_and_post_recitation_advance() {
    use crate::marks::WHOLE_AYAH;

    // 1. Peek Ayah -> Peek Word lands on word 1 of the NEXT ayah; Peek Ayah finishes that ayah.
    let mut s = session(HifzMode::HideAll);
    let mut d = Vec::new();
    s.peek_next_ayah(&mut d);
    assert_eq!(d.len(), 4);
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 1, WHOLE_AYAH))
    );

    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 0));
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 2, 1)));

    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 1));
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 2, 2)));

    // Peek Ayah mid-ayah reveals ONLY remaining words (indices 2 and 3 of 1:2).
    d.clear();
    s.peek_next_ayah(&mut d);
    assert_eq!(d.len(), 2);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 2, 2));
    assert_eq!((d[1].surah, d[1].ayah, d[1].word_in_ayah), (1, 2, 3));
    assert_eq!(
        s.revealed_through(),
        Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
    );

    // Peek Word after Peek Ayah on 1:2 jumps to first word of 1:3.
    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (1, 3, 0));
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(1, 3, 1)));

    // 2. Reciting words 0..3 of 1:1 and peeking word 4 (last word of 1:1), then peeking again
    //    MUST advance into 1:2 without dead-ending (exact Gate 2 R3 trace).
    let mut s2 = session(HifzMode::HideAll);
    s2.apply(
        &[
            upd(0, WordStatus::Revealed),
            upd(1, WordStatus::Revealed),
            upd(2, WordStatus::Revealed),
            upd(3, WordStatus::Current),
        ],
        100,
        &mut Vec::new(),
    );
    assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 1, 3)));

    let mut p1 = Vec::new();
    s2.peek_next_word(&mut p1);
    assert_eq!(p1.len(), 1);
    assert_eq!((p1[0].surah, p1[0].ayah, p1[0].word_in_ayah), (1, 1, 3));
    assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 1, 4)));

    // Previously recited words 0..3 keep clean credit (`!peeked`).
    assert!(!s2.state(0).peeked && !s2.state(1).peeked && !s2.state(2).peeked);

    let mut p2 = Vec::new();
    s2.peek_next_word(&mut p2);
    assert_eq!(p2.len(), 1);
    assert_eq!((p2[0].surah, p2[0].ayah, p2[0].word_in_ayah), (1, 2, 0));
    assert_eq!(s2.revealed_through(), Some(RevealedThrough::new(1, 2, 1)));

    let mut p3 = Vec::new();
    s2.peek_next_ayah(&mut p3);
    assert_eq!(p3.len(), 3);
    assert_eq!((p3[0].surah, p3[0].ayah, p3[0].word_in_ayah), (1, 2, 1));
    assert_eq!((p3[2].surah, p3[2].ayah, p3[2].word_in_ayah), (1, 2, 3));
    assert_eq!(
        s2.revealed_through(),
        Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
    );
}

#[test]
fn cross_surah_session_peeking_and_empty_session_safety() {
    let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
    // 1:7 (9 words), 2:1 (1 word), 2:2 (7 words)
    let (a, b) = r.passage_range((1, 7), (2, 2)).expect("range");
    let mut s = HifzSession::new(&r, a, b, HifzMode::HideAll);

    // Reveal all 9 words of 1:7 via peek_next_ayah.
    let mut d = Vec::new();
    s.peek_next_ayah(&mut d);
    assert_eq!(d.len(), 9);
    assert!(d.iter().all(|w| w.surah == 1 && w.ayah == 7));

    // Next peek_next_word crosses surah boundary 1:7 -> 2:1 word 1.
    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (2, 1, 0));
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(2, 1, 1)));

    // 2:1 has only 1 word, so the very next peek_next_word crosses 2:1 -> 2:2 word 1!
    d.clear();
    s.peek_next_word(&mut d);
    assert_eq!(d.len(), 1);
    assert_eq!((d[0].surah, d[0].ayah, d[0].word_in_ayah), (2, 2, 0));
    assert_eq!(s.revealed_through(), Some(RevealedThrough::new(2, 2, 1)));

    // Empty session does not panic and emits nothing.
    let mut empty = HifzSession::new(&r, 0, 0, HifzMode::HideAll);
    d.clear();
    empty.peek_next_word(&mut d);
    empty.peek_next_ayah(&mut d);
    assert!(d.is_empty());
    assert_eq!(empty.revealed_through(), None);
    assert_eq!(empty.summary().peeks, 0);
}

// @ai-start
#[test]
fn a_withdrawn_word_counts_only_by_its_earlier_reading() {
    let mut s = session(HifzMode::HideAll);
    let read = [upd(0, WordStatus::Revealed), upd(1, WordStatus::Revealed)];
    s.apply(&read, 0, &mut Vec::new());
    let mut d = Vec::new();
    s.apply(&[AlignEvent::Withdrawn { index: 1 }], 0, &mut d);
    assert_eq!(d[0].status, WordStatus::Pending);
    assert_eq!((s.settled_status(1), s.summary().attempted), (None, 1));

    // Read, gone back over, shown again and withdrawn: the first reading stays.
    s.apply(&read, 0, &mut Vec::new());
    s.apply(&[AlignEvent::Restart { index: 0 }], 0, &mut Vec::new());
    s.apply(&read[1..], 0, &mut Vec::new());
    s.apply(&[AlignEvent::Withdrawn { index: 1 }], 0, &mut Vec::new());
    assert_eq!(s.settled_status(1), Some(WordStatus::Revealed));
}

#[test]
fn words_shown_on_the_sounds_of_a_closing_repeat_are_not_reported() {
    let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
    let (a, b) = r.passage_range((1, 1), (1, 7)).expect("range");
    let n = (b - a) as usize;
    let mut withdrawn = 0;
    for cut in 2..n {
        for back in 1..=cut.min(4) {
            let mut aligner = Aligner::new(r.clone(), a, b, AlignerConfig::default());
            let mut s = HifzSession::new(&r, a, b, HifzMode::HideAll);
            let words = (0..cut).chain(cut - back..cut);
            let ids = words.flat_map(|w| r.primary_form(a + w as u32).to_vec());
            let mut events = Vec::new();
            for (i, id) in ids.enumerate() {
                let token = DecodedToken {
                    id,
                    start_frame: i as u32 * 2,
                    end_frame: i as u32 * 2 + 1,
                    conf: 0.9,
                };
                aligner.push_tokens(&[token], &mut events);
            }
            let went_back = events
                .iter()
                .any(|e| matches!(e, AlignEvent::Restart { .. }));
            aligner.on_pause(&mut events);
            aligner.finish(&mut events);
            if went_back {
                continue;
            }
            withdrawn += events
                .iter()
                .filter(|e| matches!(e, AlignEvent::Withdrawn { .. }))
                .count();
            s.apply(&events, 0, &mut Vec::new());
            let shown = (0..n).filter(|&w| is_settled(aligner.status(w))).count();
            assert_eq!(
                s.summary().attempted as usize,
                shown,
                "{cut} words, the last {back} again"
            );
        }
    }
    assert!(withdrawn > 0, "no take showed a word too early");
}

#[test]
fn going_back_without_a_pause_reports_just_the_words_read() {
    let r = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"));
    let (a, b) = r.passage_range((1, 1), (1, 7)).expect("range");
    let (mut takes, mut more, mut fewer) = (0, 0, 0);
    for cut in 5..(b - a) as usize {
        for to in 0..cut - 4 {
            let mut aligner = Aligner::new(r.clone(), a, b, AlignerConfig::default());
            let mut s = HifzSession::new(&r, a, b, HifzMode::HideAll);
            let words = (0..cut).chain(to..to + 4);
            let ids = words.flat_map(|w| r.primary_form(a + w as u32).to_vec());
            let mut events = Vec::new();
            for (i, id) in ids.enumerate() {
                let token = DecodedToken {
                    id,
                    start_frame: i as u32 * 2,
                    end_frame: i as u32 * 2 + 1,
                    conf: 0.9,
                };
                aligner.push_tokens(&[token], &mut events);
            }
            if !events.contains(&AlignEvent::Restart { index: to as u32 }) {
                continue;
            }
            s.apply(&events, 0, &mut Vec::new());
            takes += 1;
            let reported = |w: usize| s.settled_status(w).is_some();
            more += usize::from((cut..s.len()).any(reported));
            fewer += usize::from(!(0..cut).all(reported));
        }
    }
    assert!(takes > 100);
    // In one take the new reading passes for the next words long enough to settle one.
    assert!(
        fewer == 0 && more <= 1,
        "{more} more, {fewer} fewer of {takes}"
    );
}
// @ai-end
