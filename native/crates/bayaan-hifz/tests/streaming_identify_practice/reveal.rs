//! Passage reveal and peeks, `mark_at_char`, and the interruption lifecycle.

use std::sync::Arc;

use super::*;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::HifzPipeline;
use bayaan_hifz::marks::{
    INTERRUPTION_GIVE_UP_MS, LineWordCharSpan, MIC_SILENT_MS, RecitationLifecycleState,
    RecitationStopReason, RecitationWordMark, RevealedThrough, SessionLifecycleTracker, WHOLE_AYAH,
    WordMarkKind, WordMarkStatus, advance_revealed, is_revealed, mark_at_char, peek_ayah,
    peek_word,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::WordVisibility;

// ── 4. Passage Reveal, Cross-Surah Range, `mark_at_char` & Interruption ─────

#[test]
fn reveal_hide_text_boolean_peek_word_peek_ayah_and_cross_surah_range() {
    let reference = load_mini_ref();

    // 1. Single `recitationHideText` boolean toggle: true hides, false reveals ALL words.
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (1, 1),
        (1, 3),
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("start follow v1 hidden");
    let snap_hidden = pipe.snapshot();
    assert!(
        snap_hidden
            .iter()
            .all(|w| w.visibility == WordVisibility::Hidden)
    );

    let shown_diff = pipe.set_hide_text(false);
    assert!(
        !shown_diff.is_empty(),
        "toggling hide_text(false) must reveal hidden words"
    );
    assert!(
        pipe.snapshot()
            .iter()
            .all(|w| w.visibility == WordVisibility::Visible),
        "recitationHideText=false MUST reveal every word (never invent ProgressiveReveal)"
    );

    // Toggling back to true hides unrecited words again.
    let _ = pipe.set_hide_text(true);
    assert!(
        pipe.snapshot()
            .iter()
            .all(|w| w.visibility == WordVisibility::Hidden)
    );

    // 2. Monotonic `RevealedThrough` + `peek_word` + `peek_ayah` across ayah boundary.
    let r1 = peek_word(None, (1, 1), reference.as_ref());
    assert_eq!(r1, RevealedThrough::new(1, 1, 1));
    assert!(is_revealed(Some(r1), 1, 1, 1));
    assert!(!is_revealed(Some(r1), 1, 1, 2));

    // Monotonicity: advancing with an earlier cursor does not regress.
    let r2 = advance_revealed(Some(RevealedThrough::new(1, 1, 3)), r1);
    assert_eq!(r2, RevealedThrough::new(1, 1, 3));

    // Peek ayah finishes 1:1, then next peek_ayah advances to 1:2 WHOLE_AYAH.
    let r_end_1 = peek_ayah(Some(r2), (1, 1), reference.as_ref());
    assert_eq!(r_end_1, RevealedThrough::new(1, 1, WHOLE_AYAH));
    let r_ayah_2 = peek_ayah(Some(r_end_1), (1, 1), reference.as_ref());
    assert_eq!(r_ayah_2, RevealedThrough::new(1, 2, WHOLE_AYAH));

    // Peek word past last word of 1:1 (4 words) jumps to (1, 2, 1).
    let r_next = peek_word(
        Some(RevealedThrough::new(1, 1, 4)),
        (1, 1),
        reference.as_ref(),
    );
    assert_eq!(r_next, RevealedThrough::new(1, 2, 1));

    // 3. Cross-surah passage range (e.g., 1:6 ..= 2:2) supported natively.
    let cross_pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (1, 6),
        (2, 2),
        false,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("cross-surah passage 1:6..=2:2 must succeed");
    let cross_snap = cross_pipe.snapshot();
    assert!(cross_snap.iter().any(|w| w.surah == 1));
    assert!(cross_snap.iter().any(|w| w.surah == 2));
    assert_eq!(cross_pipe.snapshot().len(), cross_snap.len());
}

#[test]
fn mark_at_char_matches_origin_develop_recitation_tap_cases() {
    // 1:1 port of `develop-ref/components/mushaf/skia/__tests__/recitationTap.test.ts`
    let spans = [
        LineWordCharSpan {
            start_char: 0,
            word_end_char: 3,
            surah: 1,
            ayah: 1,
            word_position_1based: 1,
        },
        LineWordCharSpan {
            start_char: 5,
            word_end_char: 9,
            surah: 1,
            ayah: 1,
            word_position_1based: 2,
        },
        LineWordCharSpan {
            start_char: 11,
            word_end_char: 15,
            surah: 1,
            ayah: 1,
            word_position_1based: 3,
        },
    ];
    let mk = |word_0based: u16, kind: WordMarkKind| RecitationWordMark {
        surah: 1,
        ayah: 1,
        word: word_0based,
        total_words: 4,
        kind,
        status: WordMarkStatus::Mistake,
        since_ms: 1_000,
    };

    // 1. Empty marks -> None.
    assert_eq!(mark_at_char(&spans, 2, &[]), None);

    // 2. Tapping a Missed/Wrong word returns that red mark.
    let wrong = mk(1, WordMarkKind::Wrong);
    assert_eq!(mark_at_char(&spans, 5, &[wrong]), Some(wrong));
    assert_eq!(mark_at_char(&spans, 9, &[wrong]), Some(wrong));
    assert_eq!(mark_at_char(&spans, 4, &[wrong]), None);

    // 3. Added mark hits on gap (`start_char - 1 == 4`), start (`5`), AND inside the word (`7`).
    let added = mk(1, WordMarkKind::Added);
    assert_eq!(mark_at_char(&spans, 4, &[added]), Some(added));
    assert_eq!(mark_at_char(&spans, 5, &[added]), Some(added));
    assert_eq!(mark_at_char(&spans, 7, &[added]), Some(added));
    assert_eq!(mark_at_char(&spans, 3, &[added]), None);

    // 4. Red mark takes precedence over Added mark when tapping inside the same word,
    //    while tapping the gap (`4`) still hits the Added mark!
    let both = [added, wrong];
    assert_eq!(mark_at_char(&spans, 6, &both), Some(wrong));
    assert_eq!(mark_at_char(&spans, 4, &both), Some(added));

    // 5. Added mark on the first word of a line (`start_char == 0`) does not underflow.
    let added_first = mk(0, WordMarkKind::Added);
    assert_eq!(mark_at_char(&spans, 0, &[added_first]), Some(added_first));
    assert_eq!(mark_at_char(&spans, 2, &[added_first]), Some(added_first));
}

#[test]
fn session_lifecycle_interruption_hold_and_watchdogs_match_session_runner() {
    let mut lc = SessionLifecycleTracker::new();
    assert_eq!(lc.state(), RecitationLifecycleState::Idle);
    assert!(lc.should_ignore_pcm());

    lc.start_listening(1_000);
    assert_eq!(lc.state(), RecitationLifecycleState::Listening);
    assert!(!lc.should_ignore_pcm());

    // Hold while viewing mistake sheet ignores PCM without stopping mic.
    assert!(lc.hold());
    assert_eq!(lc.state(), RecitationLifecycleState::Held);
    assert!(lc.should_ignore_pcm());
    assert_eq!(lc.check_watchdog(10_000), None);
    assert!(lc.release(10_000));
    assert_eq!(lc.state(), RecitationLifecycleState::Listening);

    // Interruption begins -> Paused; resumes within 60s -> Listening.
    assert!(lc.on_interruption_began(11_000));
    assert_eq!(lc.state(), RecitationLifecycleState::Paused);
    assert!(lc.should_ignore_pcm());
    assert_eq!(
        lc.check_watchdog(11_000 + INTERRUPTION_GIVE_UP_MS - 1),
        None
    );
    assert_eq!(lc.on_interruption_ended(20_000, true), None);
    assert_eq!(lc.state(), RecitationLifecycleState::Listening);

    // Interruption lasting >= 60s ends session with `Interruption`.
    assert!(lc.on_interruption_began(21_000));
    assert_eq!(
        lc.check_watchdog(21_000 + INTERRUPTION_GIVE_UP_MS),
        Some(RecitationStopReason::Interruption)
    );
    assert_eq!(lc.state(), RecitationLifecycleState::Idle);

    // Mic silence > 3s while listening ends session with `MicSilent`.
    lc.start_listening(50_000);
    lc.on_pcm_chunk(51_000);
    assert_eq!(lc.check_watchdog(51_000 + MIC_SILENT_MS), None);
    assert_eq!(
        lc.check_watchdog(51_000 + MIC_SILENT_MS + 1),
        Some(RecitationStopReason::MicSilent)
    );
    assert_eq!(lc.state(), RecitationLifecycleState::Idle);
}

#[test]
fn pipeline_peek_next_word_and_ayah_advance_across_surah_and_clamp_at_quran_end() {
    let reference = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));

    // 1. Multi-tap peek_next_word across ayah & surah boundary (`1:7` -> `2:1` -> `2:2`)
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (1, 7),
        (2, 2),
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("start cross-surah follow v1");

    // 1:7 has 9 words; tapping peek_next_word 9 times reveals all 9 one by one.
    for pos in 1..=9u16 {
        let diff = pipe.peek_next_word();
        assert_eq!(diff.len(), 1);
        assert_eq!(
            (diff[0].surah, diff[0].ayah, diff[0].word_in_ayah),
            (1, 7, pos - 1)
        );
        assert!(diff[0].peeked);
        assert_eq!(diff[0].visibility, WordVisibility::Visible);
        assert_eq!(
            pipe.revealed_through(),
            Some(RevealedThrough::new(1, 7, pos))
        );
    }

    // 10th tap crosses surah boundary `1:7` -> `2:1:1`.
    let w_2_1 = pipe.peek_next_word();
    assert_eq!(w_2_1.len(), 1);
    assert_eq!(
        (w_2_1[0].surah, w_2_1[0].ayah, w_2_1[0].word_in_ayah),
        (2, 1, 0)
    );
    assert_eq!(pipe.revealed_through(), Some(RevealedThrough::new(2, 1, 1)));

    // 11th tap crosses 1-word ayah `2:1` -> `2:2:1`.
    let w_2_2 = pipe.peek_next_word();
    assert_eq!(w_2_2.len(), 1);
    assert_eq!(
        (w_2_2[0].surah, w_2_2[0].ayah, w_2_2[0].word_in_ayah),
        (2, 2, 0)
    );
    assert_eq!(pipe.revealed_through(), Some(RevealedThrough::new(2, 2, 1)));

    // Next peek_next_ayah finishes remaining 6 words of `2:2` (`2:2:WHOLE_AYAH`).
    let rest_2_2 = pipe.peek_next_ayah();
    assert_eq!(rest_2_2.len(), 6);
    assert!(
        rest_2_2
            .iter()
            .all(|w| w.surah == 2 && w.ayah == 2 && w.peeked)
    );
    assert_eq!(
        pipe.revealed_through(),
        Some(RevealedThrough::new(2, 2, WHOLE_AYAH))
    );

    // Next peek_next_ayah advances `revealed_through` beyond local passage slice into `2:3`
    // via `ReferenceIndex` `RevealSource`, with empty local passage diff.
    let beyond = pipe.peek_next_ayah();
    assert!(beyond.is_empty());
    assert_eq!(
        pipe.revealed_through(),
        Some(RevealedThrough::new(2, 3, WHOLE_AYAH))
    );

    // 2. Interleaved `peek_next_ayah` -> `peek_next_ayah` -> `peek_next_word` on Al-Fatihah 1:1..=1:3.
    let mut fatiha = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (1, 1),
        (1, 3),
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("start fatiha");
    assert_eq!(fatiha.peek_next_ayah().len(), 4);
    assert_eq!(
        fatiha.revealed_through(),
        Some(RevealedThrough::new(1, 1, WHOLE_AYAH))
    );
    assert_eq!(fatiha.peek_next_ayah().len(), 4);
    assert_eq!(
        fatiha.revealed_through(),
        Some(RevealedThrough::new(1, 2, WHOLE_AYAH))
    );
    let first_of_1_3 = fatiha.peek_next_word();
    assert_eq!(first_of_1_3.len(), 1);
    assert_eq!(
        (
            first_of_1_3[0].surah,
            first_of_1_3[0].ayah,
            first_of_1_3[0].word_in_ayah
        ),
        (1, 3, 0)
    );
    assert_eq!(
        fatiha.revealed_through(),
        Some(RevealedThrough::new(1, 3, 1))
    );
    assert_eq!(fatiha.summary().peeks, 3);

    // 3. End-of-Quran clamping at Surah An-Nas (114:6).
    let mut nas = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (114, 5),
        (114, 6),
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("start nas");
    assert_eq!(nas.peek_next_ayah().len(), 5); // 114:5
    assert_eq!(nas.peek_next_ayah().len(), 3); // 114:6
    assert_eq!(
        nas.revealed_through(),
        Some(RevealedThrough::new(114, 6, WHOLE_AYAH))
    );
    assert_eq!(nas.summary().peeks, 2);

    // Repeated peeks at 114:6 MUST clamp cleanly (no-op, peeks count stays 2).
    assert!(nas.peek_next_word().is_empty());
    assert!(nas.peek_next_ayah().is_empty());
    assert_eq!(
        nas.revealed_through(),
        Some(RevealedThrough::new(114, 6, WHOLE_AYAH))
    );
    assert_eq!(nas.summary().peeks, 2);
}
