//! The full two-pass `secondLook` inside `HifzPipeline`.

use std::sync::Arc;

use super::*;
use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, JudgePass, PipelineConfig};
use bayaan_hifz::judge::{self, Answer, CHECK_QUEUE_CAP, CHECK_TIMEOUT_MS};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::HifzMode;
use bayaan_hifz::tokens::VOCAB_SIZE;

#[test]
fn two_pass_second_look_pass2_keeps_when_inner_gap_below_minus_3_34_and_cancels_when_above() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());

    // Case A: Pass 1 -> Answer::Neither (per_letter > -6.0, len >= 3) -> emits Pass 2 padded request
    //         Pass 2 hears الرخمن (changed inner letter -> inner_gap << -3.34) -> KEEPS mistake!
    let mut pipe_keep = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
    let step1 = pipe_keep.submit_judge_logits_step(2, &p1_lp, p1_frames);
    assert_eq!(step1.answer, Answer::Neither);
    let per_letter = step1.per_letter.expect("per_letter");
    assert!(
        per_letter > -6.0,
        "expected moderate per_letter > -6.0, got {per_letter}"
    );
    let (sf, ef) = step1.word_span.expect("word_span");
    assert!(sf >= 0 && ef >= sf, "valid word_span ({sf}, {ef})");

    let padded_req = step1.padded_request.expect("Pass-2 padded_request emitted");
    assert_eq!(padded_req.pass, JudgePass::PaddedWord);
    assert_eq!(padded_req.word_index, 2);
    assert_eq!(padded_req.timeout_ms, CHECK_TIMEOUT_MS);
    // Padded audio has >= 0.2s speech + 2.0s digital silence >= 220 mel frames.
    assert!(
        padded_req.fbank_frames >= 220,
        "expected >= 220 mel frames with 2.0s silence padding, got {}",
        padded_req.fbank_frames
    );

    // Feed Pass-2 log-probs where inner letter ح was pronounced خ (inner_gap <= -3.34 -> KEEP).
    let mut changed = ref_idx.letters(2).to_vec();
    changed[3] = judge::letter_id('خ').expect("خ");
    let (p2_bad_lp, p2_bad_frames) = say_tokens(&changed, 2001, 25);
    let diff_keep = pipe_keep.submit_padded_judge_logits(2, &p2_bad_lp, p2_bad_frames as u32);
    assert_eq!(pipe_keep.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(diff_keep.summary.wrong, 1);
    assert_eq!(pipe_keep.judge_stats().padded_looks, 1);

    // Case B: Same Pass 1 -> Pass 2 hears the written word الرحمن cleanly (inner_gap > -3.34) -> CANCELS!
    let mut pipe_cancel = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let step1_b = pipe_cancel.submit_judge_logits_step(2, &p1_lp, p1_frames);
    assert!(step1_b.padded_request.is_some());
    let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 2000, 25);
    let diff_cancel = pipe_cancel.submit_padded_judge_logits(2, &p2_good_lp, p2_good_frames as u32);
    assert_eq!(pipe_cancel.snapshot()[2].status, WordStatus::Revealed);
    assert_eq!(diff_cancel.summary.wrong, 0);
    assert_eq!(pipe_cancel.judge_stats().cancelled, 1);
}

#[test]
fn two_pass_second_look_timeout_queue_cap_and_corrupt_output_fail_open() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());

    // 1. CHECK_TIMEOUT_MS = 2000 fail-open:
    let mut pipe_to = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    assert_eq!(pipe_to.pending_judge_count(), 1);
    let before = pipe_to.expire_timed_out_checks(pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS - 1);
    assert!(before.new_mistakes.is_empty());
    assert_eq!(pipe_to.pending_judge_count(), 1);

    let after = pipe_to.expire_timed_out_checks(pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS);
    assert_eq!(pipe_to.pending_judge_count(), 0);
    assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(after.summary.wrong, 1);
    assert_eq!(pipe_to.judge_stats().timeouts, 1);
    assert_eq!(pipe_to.judge_stats().failed_open, 1);

    // 2. Corrupt ORT output fails open immediately:
    let mut pipe_corrupt = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
    let mut bad_lp = vec![-2.0f32; 20 * judge::VOCAB];
    bad_lp[5 * judge::VOCAB + 3] = -400_000.0;
    let corrupt_step = pipe_corrupt.submit_judge_logits_step(2, &bad_lp, 20);
    assert!(corrupt_step.padded_request.is_none());
    assert_eq!(pipe_corrupt.snapshot()[2].status, WordStatus::Mistake);
    assert_eq!(pipe_corrupt.judge_stats().failed_open, 1);

    // 3. CHECK_QUEUE_CAP = 4 overflow fails open immediately:
    let mut pipe_cap = HifzPipeline::new_with_assets(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 7),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
        alts,
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");
    let _ = pipe_cap.push_pcm(&voiced_pcm(6.0));

    // Inject 5 separate wrong words spaced by 2 clean words each so the aligner settles 5 suspects!
    // Fatiha has 29 words (0..29). Corrupt indices 2, 5, 8, 11, 14 with a mismatched word from Surah 112.
    let wrong_word = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut phonemes = Vec::new();
    let bad_indices = [2u32, 5, 8, 11, 14];
    for g in 0..20u32 {
        if bad_indices.contains(&g) {
            phonemes.extend_from_slice(wrong_word);
        } else {
            phonemes.extend_from_slice(ref_idx.primary_form(g));
        }
    }
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe_cap.push_ctc_logits(chunk);
    }
    let _ = pipe_cap.finish();
    assert!(
        pipe_cap.pending_judge_count() <= CHECK_QUEUE_CAP,
        "pending checks {} exceeded CHECK_QUEUE_CAP ({CHECK_QUEUE_CAP})",
        pipe_cap.pending_judge_count()
    );
    assert!(
        pipe_cap.judge_stats().dropped_queue_full >= 1
            || pipe_cap.summary().wrong + pipe_cap.summary().skipped >= 1,
        "5th suspect must fail open when queue reaches cap ({:?})",
        pipe_cap.judge_stats()
    );
}
