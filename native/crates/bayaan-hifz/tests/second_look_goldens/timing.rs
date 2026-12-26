//! Repair regressions: ring length, judge clocks and the final word at finish.

use std::sync::Arc;

use super::*;
use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, JudgePass, PipelineConfig, RING_SECONDS};
use bayaan_hifz::fbank::SAMPLE_RATE;
use bayaan_hifz::judge::V1_SETTLE_CHECKS_MS;
use bayaan_hifz::marks::WordMarkKind;
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::VOCAB_SIZE;

// ── 7. Repair Regression Tests (`BLOCKER-2`, `BLOCKER-5`, `MAJOR-3`, `MAJOR-4`) ──

#[test]
fn ring_buffer_retains_full_60_seconds_960000_samples() {
    assert_eq!(RING_SECONDS, 60);
    assert_eq!(V1_SETTLE_CHECKS_MS, 3_000);
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe =
        HifzPipeline::new(ref_idx, (1, 1), (1, 2), PipelineConfig::default()).expect("pipe");

    // 59 seconds fits completely without evicting sample 0.
    let one_sec = vec![0i16; SAMPLE_RATE];
    for _ in 0..59 {
        let _ = pipe.push_pcm(&one_sec);
    }
    assert_eq!(pipe.ring_written(), (59 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_oldest(), 0);

    // 62 seconds wraps cleanly while retaining the full 60 s (960,000 samples).
    for _ in 0..3 {
        let _ = pipe.push_pcm(&one_sec);
    }
    assert_eq!(pipe.ring_written(), (62 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_oldest(), (2 * SAMPLE_RATE) as u64);
    assert_eq!(pipe.ring_written() - pipe.ring_oldest(), 960_000);
}

#[test]
fn blocker2_external_wall_clock_decouples_judge_timeouts_from_audio_clock_after_hold() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        false,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    // Stream 3 s of audio at wall clock 0..=3000 ms.
    let _ = pipe.push_pcm_at(&voiced_pcm(3.0), 3_000);
    assert_eq!(pipe.audio_clock_ms(), 3_000);

    // Simulate a 4-second hold (user opens RecitationMistakeSheet; no PCM arrives).
    // Wall clock advances to 7_000 ms while audio_clock_ms stays frozen at 3_000 ms!
    pipe.set_clock_ms(7_000);
    let _ = pipe.push_pcm_at(&voiced_pcm(0.5), 7_500);
    assert_eq!(pipe.audio_clock_ms(), 3_500);

    // Emit a suspect AFTER the hold at wall clock 7_600 ms.
    let mut phonemes = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits_at(chunk, 7_600);
    }
    assert_eq!(
        pipe.pending_judge_count(),
        1,
        "post-hold suspect must remain pending"
    );

    // At wall clock 9_599 ms (1_999 ms after 7_600, even though 9_599 - audio_clock(3_500) = 6_099 ms!),
    // the check MUST NOT have timed out!
    let before = pipe.expire_timed_out_checks(9_599);
    assert!(before.new_mistakes.is_empty());
    assert_eq!(pipe.pending_judge_count(), 1);

    // At wall clock 9_600 ms (exactly 2_000 ms after 7_600), it MUST time out and fail open!
    let after = pipe.expire_timed_out_checks(9_600);
    assert_eq!(pipe.pending_judge_count(), 0);
    assert_eq!(after.summary.wrong, 1);
    assert_eq!(pipe.judge_stats().timeouts, 1);
}

#[test]
fn blocker5_finish_emits_final_word_suspect_and_fail_open_never_drops_it() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 1),
        false,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    let _ = pipe.push_pcm(&voiced_pcm(2.5));

    // Recite 1:1 with the FINAL word (word 3 = الرحيم) replaced by an unrelated word from 112:3.
    let unrelated = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut phonemes = Vec::new();
    for g in [0u32, 1, 2] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    phonemes.extend_from_slice(unrelated);
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    // Before finish(), the final word is still unsettled so summary.wrong == 0.
    assert_eq!(pipe.summary().wrong, 0);

    // 1. finish() settles final word 3 and emits a Pass-1 JudgeRequest for word 3!
    let finished = pipe.finish();
    assert!(
        finished
            .judge_requests
            .iter()
            .any(|r| r.word_index == 3 && r.pass == JudgePass::FirstPass),
        "finish() must emit Pass-1 JudgeRequest for wrong final word 3, got {:?}",
        finished.judge_requests
    );
    assert_eq!(pipe.pending_judge_count(), 1);

    // 2. Calling fail_open_all_pending() AFTER finish() guarantees final-word mistake is surfaced
    //    in active_marks() and summary — never silently dropped!
    let fo = pipe.fail_open_all_pending();
    assert_eq!(pipe.pending_judge_count(), 0);
    assert_eq!(fo.summary.wrong, 1);
    assert_eq!(pipe.snapshot()[3].status, WordStatus::Mistake);
    let marks = pipe.active_marks();
    assert!(
        marks
            .iter()
            .any(|m| m.surah == 1 && m.ayah == 1 && m.word == 3 && m.kind == WordMarkKind::Wrong),
        "final-word mistake must appear in active_marks(), got {marks:?}"
    );
}
