//! `PracticeEngine`: correction retries, tracking, verdicts and the timeout.

use std::collections::HashSet;
use std::sync::Arc;

use super::*;
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::identify::{IdentifyIndex, TilawaEngineVersion};
use bayaan_hifz::practice::{
    PracticeCorrectionFlag, PracticeCorrectionKind, PracticeCorrectionSource, PracticeEngine,
    PracticeMode, PracticeOutcome, PracticeTarget, judge_practice,
};
use bayaan_hifz::tokens::VOCAB_SIZE;

// ── 3. `PracticeEngine` (`PracticeService.ts` + `practice/judge.ts`) ────────

#[test]
fn practice_engine_correction_retry_loop_and_structural_flags() {
    let reference = load_mini_ref();
    let index = Arc::new(IdentifyIndex::build(&reference));

    // Practice 1:1..=1:4 in Correction mode (`structural: true`).
    let target = PracticeTarget {
        from: Some((1, 1)),
        to: Some((1, 4)),
        mode: PracticeMode::Correction,
        ..PracticeTarget::default()
    };
    let mut engine = PracticeEngine::new(Arc::clone(&reference), Arc::clone(&index), target)
        .expect("start practice");
    assert_eq!(engine.attempt(), 1);

    // Attempt 1: Recite 1:1, SKIP 1:2, recite 1:3 + 1:4 -> triggers structural `skippedAyah` flag!
    let _ = engine.push_pcm(&ambient_silence_pcm());
    let _ = engine.push_pcm(&speech_pcm(800));
    let _ = engine.drain_tail_windows();
    let skipped_toks = ayah_phonemes(&reference, &[(1, 1), (1, 3), (1, 4)]);
    let skipped_logits = synthetic_tilawa_logits(&skipped_toks, 2, 2);
    for chunk in skipped_logits.chunks(VOCAB_SIZE * 8) {
        let _ = engine.push_ctc_logits(chunk);
    }
    let summary_attempt1 = engine.finish();
    assert_eq!(summary_attempt1.attempt, 1);
    assert_eq!(
        summary_attempt1.outcome,
        PracticeOutcome::Flagged,
        "skipping ayah 1:2 must produce Flagged outcome, got {:?}",
        summary_attempt1
    );
    assert!(
        summary_attempt1
            .flags
            .iter()
            .any(|f| f.shown_kind == "skippedAyah" && f.surah == 1 && f.ayah == 2),
        "must emit structural skippedAyah flag for 1:2, got {:?}",
        summary_attempt1.flags
    );

    // Retry Attempt 2: Recite all of 1:1..=1:4 cleanly -> must pass as `Clean`!
    let snap2 = engine.retry_attempt();
    assert_eq!(engine.attempt(), 2);
    assert!(!snap2.is_empty());

    let _ = engine.push_pcm(&ambient_silence_pcm());
    let _ = engine.push_pcm(&speech_pcm(800));
    let _ = engine.drain_tail_windows();
    let clean_toks = ayah_phonemes(&reference, &[(1, 1), (1, 2), (1, 3), (1, 4)]);
    let clean_logits = synthetic_tilawa_logits(&clean_toks, 2, 2);
    let mut last_attempt = 0;
    for chunk in clean_logits.chunks(VOCAB_SIZE * 8) {
        last_attempt = engine.push_ctc_logits(chunk).attempt;
    }
    assert_eq!(last_attempt, 2);
    let summary_attempt2 = engine.finish();
    assert_eq!(summary_attempt2.attempt, 2);
    assert_eq!(
        summary_attempt2.outcome,
        PracticeOutcome::Clean,
        "clean retry must finish Clean, got {:?}",
        summary_attempt2
    );
    assert!(summary_attempt2.flags.is_empty());
    assert!(summary_attempt2.accuracy_percent >= 99.0);

    // @ai-start
    // A different ayah altogether is `other`, not a similar-verse slip (`judge.ts`).
    let mut other_engine = PracticeEngine::new(
        Arc::clone(&reference),
        index,
        PracticeTarget {
            from: Some((1, 2)),
            to: Some((1, 2)),
            mode: PracticeMode::Correction,
            ..PracticeTarget::default()
        },
    )
    .expect("start other-ayah practice");
    let outside_toks = ayah_phonemes(&reference, &[(112, 1)]);
    let _ = other_engine.push_ctc_logits(&synthetic_tilawa_logits(&outside_toks, 2, 2));
    let other_summary = other_engine.finish();
    assert_eq!(other_summary.outcome, PracticeOutcome::Other);
    assert!(other_summary.flags.is_empty(), "{:?}", other_summary.flags);
    // @ai-end
}

#[test]
fn practice_engine_tracking_mode_and_judge_practice_matrix() {
    let reference = load_mini_ref();
    let index = Arc::new(IdentifyIndex::build(&reference));

    // Tracking mode accepting either 112:1 or 114:1.
    let target = PracticeTarget {
        from: None,
        to: None,
        mode: PracticeMode::Tracking,
        accept: vec![(112, 1), (114, 1)],
        ..PracticeTarget::default()
    };
    let mut engine = PracticeEngine::new(Arc::clone(&reference), Arc::clone(&index), target)
        .expect("start tracking practice");
    let toks = ayah_phonemes(&reference, &[(112, 1)]);
    let _ = engine.push_ctc_logits(&synthetic_tilawa_logits(&toks, 2, 2));
    let sum = engine.finish();
    assert_eq!(sum.outcome, PracticeOutcome::Clean);

    // Exhaustive `judge_practice` matrix (Clean / Flagged / Partial / Other / Nothing + dismissal).
    let flag_word = PracticeCorrectionFlag::build(
        PracticeCorrectionKind::PossibleSubstitution,
        PracticeCorrectionSource::Word,
        1,
        2,
        1,
        4,
    );
    assert_eq!(flag_word.shown_kind, "differentWord");
    assert_eq!(flag_word.key, "differentWord:1:2:1");

    let flag_similar = PracticeCorrectionFlag::build(
        PracticeCorrectionKind::PossibleSubstitution,
        PracticeCorrectionSource::SimilarVerse,
        1,
        2,
        3,
        4,
    );
    assert_eq!(flag_similar.shown_kind, "similarAyah");
    // Ayah-level kinds normalize word index to 0 matching `flags.ts::toShownFlag`.
    assert_eq!(flag_similar.word, 0);
    assert_eq!(flag_similar.key, "similarAyah:1:2:0");

    let flag_skip_ayah = PracticeCorrectionFlag::build(
        PracticeCorrectionKind::PossibleSkippedAyah,
        PracticeCorrectionSource::AyahOrder,
        1,
        2,
        2,
        4,
    );
    assert_eq!(flag_skip_ayah.shown_kind, "skippedAyah");
    assert_eq!(flag_skip_ayah.word, 0);
    assert_eq!(flag_skip_ayah.key, "skippedAyah:1:2:0");

    let empty = HashSet::new();
    // Nothing
    assert_eq!(
        judge_practice(&[(1, 1)], false, &[], &[], &empty).0,
        PracticeOutcome::Nothing
    );
    // Other
    assert_eq!(
        judge_practice(&[(1, 1)], false, &[(112, 1, 0.95)], &[], &empty).0,
        PracticeOutcome::Other
    );
    // Partial (only 1 of 2 wanted ayahs recited)
    assert_eq!(
        judge_practice(&[(1, 1), (1, 2)], false, &[(1, 1, 0.98)], &[], &empty).0,
        PracticeOutcome::Partial
    );
    // Flagged -> becomes Clean once dismissed!
    let (flagged, shown) = judge_practice(
        &[(1, 1), (1, 2)],
        false,
        &[(1, 1, 0.98), (1, 2, 0.95)],
        std::slice::from_ref(&flag_word),
        &empty,
    );
    assert_eq!(flagged, PracticeOutcome::Flagged);
    assert_eq!(shown.len(), 1);

    let dismissed: HashSet<String> = [flag_word.key.clone()].into_iter().collect();
    let (after_dismiss, shown_after) = judge_practice(
        &[(1, 1), (1, 2)],
        false,
        &[(1, 1, 0.98), (1, 2, 0.95)],
        &[flag_word],
        &dismissed,
    );
    assert_eq!(after_dismiss, PracticeOutcome::Clean);
    assert!(shown_after.is_empty());
}

#[test]
fn practice_engine_enforces_practice_timeout_ms_on_continuous_silence() {
    use bayaan_hifz::practice::{PRACTICE_TIMEOUT_MS, PracticeStopReason};

    let reference = load_mini_ref();
    let index = Arc::new(IdentifyIndex::build(&reference));

    for mode in [PracticeMode::Correction, PracticeMode::Tracking] {
        let mut engine = PracticeEngine::new(
            Arc::clone(&reference),
            Arc::clone(&index),
            PracticeTarget {
                from: Some((1, 1)),
                to: Some((1, 1)),
                mode,
                accept: Vec::new(),
                timeout_ms: PRACTICE_TIMEOUT_MS,
                dismissed_flag_keys: Vec::new(),
                engine_version: TilawaEngineVersion::V1,
            },
        )
        .expect("start practice engine");

        let silence_1s = vec![0i16; SAMPLE_RATE];
        for _ in 0..24 {
            let step = engine.push_pcm(&silence_1s);
            assert_eq!(step.window_count, 0);
            assert_eq!(
                engine.should_stop_reason(),
                None,
                "must not time out before 25s in {mode:?}"
            );
            assert!(!engine.is_timed_out());
        }

        // Cross 25,000 ms (PRACTICE_TIMEOUT_MS) on pure silence -> MUST trigger NotFound!
        let _ = engine.push_pcm(&silence_1s);
        let _ = engine.push_pcm(&vec![0i16; SAMPLE_RATE / 2]);
        assert_eq!(
            engine.should_stop_reason(),
            Some(PracticeStopReason::NotFound),
            "continuous silence >= 25s must trigger PracticeStopReason::NotFound in {mode:?}"
        );
        assert!(engine.is_timed_out());

        // Even an empty CTC poll reports the timeout reason cleanly.
        let upd = engine.push_ctc_logits(&[]);
        assert_eq!(upd.should_stop_reason, Some(PracticeStopReason::NotFound));

        let summary = engine.finish();
        assert_eq!(summary.outcome, PracticeOutcome::Nothing);
        assert!(summary.listened_ms >= PRACTICE_TIMEOUT_MS);

        // Retry resets the timeout state cleanly for attempt 2.
        let _ = engine.retry_attempt();
        assert_eq!(engine.should_stop_reason(), None);
        assert!(!engine.is_timed_out());
    }
}
