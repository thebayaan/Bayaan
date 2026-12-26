//! Second-look check tests.

use super::*;

#[test]
fn full_recitation_through_engine_scores_100_percent() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = HifzPipeline::new(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: false,
            hint_after_ms: 4_000,
        },
    )
    .expect("pipe");

    let (start, end) = ref_idx.passage_range((1, 1), (1, 3)).expect("range");
    let phonemes: Vec<u8> = (start..end)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let final_diff = pipe.finish();
    assert_eq!(final_diff.summary.total_words, end - start);
    assert_eq!(final_diff.summary.correct, end - start);
    assert_eq!(final_diff.summary.wrong, 0);
    assert!((final_diff.summary.accuracy_percent - 100.0).abs() < 0.01);
    assert!(
        pipe.snapshot()
            .iter()
            .all(|w| w.visibility == WordVisibility::Visible)
    );
}

#[test]
fn second_look_judge_dismisses_false_positive_via_engine() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = HifzPipeline::new(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
    )
    .expect("pipe");

    let _ = pipe.push_pcm(&voiced_pcm(2.0));

    let mut phonemes: Vec<u8> = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        phonemes.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&phonemes);
    let mut reqs = Vec::new();
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        reqs.extend(pipe.push_ctc_logits(chunk).judge_requests);
    }
    reqs.extend(pipe.finish().judge_requests);
    let req = reqs
        .iter()
        .find(|r| r.word_index == 2)
        .expect("judge req for word 2");
    assert_eq!(req.pass, JudgePass::FirstPass);
    assert_eq!(req.timeout_ms, CHECK_TIMEOUT_MS);
    assert!(req.fbank_frames >= 16);
    assert_eq!(
        req.fbank_features.len(),
        req.fbank_frames as usize * NUM_BINS
    );

    let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("ayah 1");
    let mut seq = vec![0usize; 3];
    for g in a0..a1 {
        if g > a0 {
            seq.push(usize::from(judge::WORD));
            seq.push(0);
        }
        for &l in ref_idx.letters(g) {
            seq.push(usize::from(l));
            seq.push(0);
        }
    }
    let mut jlp = Vec::new();
    for &c in &seq {
        let mut row = vec![-12.0f32; judge::VOCAB];
        row[c] = -0.01;
        jlp.extend(row);
    }
    let verdict = pipe.submit_judge_logits(2, &jlp, seq.len() as u32);
    assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
    assert_eq!(verdict.summary.wrong, 0);
}

#[test]
fn single_consonant_defect_wakes_second_look_and_forward_skip_is_not_swallowed() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));

    // 1. Single-consonant substitution on a longer word (`العالمين`, word 7) MUST wake the
    //    second-look judge even though `frac >= 0.72` (previously rubber-stamped at 0.60!).
    let mut pipe = HifzPipeline::new_with_assets(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");
    let _ = pipe.push_pcm(&voiced_pcm(4.0));
    let mut ph = Vec::new();
    for g in 0..10u32 {
        let mut form = ref_idx.primary_form(g).to_vec();
        if g == 7 {
            // Swap a consonant inside `العالمين` (e.g. `م` -> `ق`) so only 1 consonant differs!
            let qaf = crate::tokens::id_of('ق').expect("ق");
            if let Some(slot) = form
                .iter_mut()
                .find(|&&mut p| !crate::tokens::is_vowel(p) && p != qaf)
            {
                *slot = qaf;
            }
        }
        ph.extend_from_slice(&form);
    }
    let mut reqs = Vec::new();
    for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
        reqs.extend(pipe.push_ctc_logits(chunk).judge_requests);
    }
    reqs.extend(pipe.finish().judge_requests);
    assert!(
        reqs.iter().any(|r| r.word_index == 7 && !r.is_added),
        "single-consonant mistake on long word 7 must wake secondLook judge, got: {:?}",
        reqs.iter()
            .map(|r| (r.word_index, r.is_added))
            .collect::<Vec<_>>()
    );

    // 2. Multi-word forward skip (`<= 3` whole ayahs: skip words 2..5 = 3 words) MUST NOT be
    //    silently swallowed by `try_resync` — skipped words MUST be marked `Skipped`!
    let mut skip_pipe = HifzPipeline::new(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 5),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: false,
            hint_after_ms: 4_000,
        },
    )
    .expect("skip pipe");
    let mut skip_ph = Vec::new();
    for g in [0u32, 1, 5, 6, 7, 8, 9, 10, 11, 12] {
        skip_ph.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&skip_ph).chunks(VOCAB_SIZE * 8) {
        let _ = skip_pipe.push_ctc_logits(chunk);
    }
    let skip_fin = skip_pipe.finish();
    assert!(
        skip_fin.summary.skipped >= 3,
        "3-word skip (words 2..5) must be reported as skipped (not erased by resync), got {:?}",
        skip_fin.summary
    );
}

#[test]
fn deferred_second_look_checks_are_not_failed_open_at_2s_timeout_and_promote_to_judge() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("load"));
    let mut pipe = HifzPipeline::new(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 5),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: true,
            hint_after_ms: 4_000,
        },
    )
    .expect("pipe");

    // Feed 4s of audio so the ring has valid audio and external clock starts at 1_000 ms.
    let _ = pipe.push_pcm_at(&voiced_pcm(4.0), 1_000);

    // Leave out words 2 and 3: a skipped passage waits `skipped.after_seconds` (4 s) of audio
    // in `deferred_checks` before waking `quran-asr-small`.
    let mut ph = Vec::new();
    for g in [0u32, 1, 4, 5, 6, 7] {
        ph.extend_from_slice(ref_idx.primary_form(g));
    }
    let mut emitted = Vec::new();
    for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
        let d = pipe.push_ctc_logits_at(chunk, 1_500);
        emitted.extend(d.judge_requests);
    }

    assert!(emitted.is_empty(), "the skip check must still be deferred");
    assert!(!pipe.deferred_checks.is_empty());

    // At +2.5s (past `CHECK_TIMEOUT_MS = 2000`, before the skipped passage's own wait ends),
    // `expire_timed_out_checks` MUST NOT fail-open a `deferred_check` into a confirmed mistake!
    let early = pipe.expire_timed_out_checks(4_000);
    assert!(
        early.new_mistakes.is_empty(),
        "deferred check must NEVER fail-open at 2s CHECK_TIMEOUT_MS: {:?}",
        early.new_mistakes
    );
    assert_eq!(
        pipe.judge_stats().failed_open,
        0,
        "deferred check must not increment failed_open before judge even runs"
    );

    // Once the full wait budget (4s + 1.5s) elapses, `expire_timed_out_checks` promotes it
    // into a real `JudgeRequest` instead of blindly marking it red!
    let late = pipe.expire_timed_out_checks(15_000);
    emitted.extend(late.judge_requests);
    assert!(
        !emitted.is_empty(),
        "overdue deferred check must promote to a real JudgeRequest for quran-asr-small"
    );
    assert_eq!(
        pipe.judge_stats().failed_open,
        0,
        "promoted deferred check must still wait for quran-asr-small rather than failing open"
    );
}

// @ai-start
/// Asserts the pending check of `word` has the audio up to the word's own end.
fn assert_slice_covers(pipe: &HifzPipeline, word: u32) {
    let (from, to) = pipe.aligner.word_frames(word as usize).expect("frames");
    assert!(to > from, "word {word} was heard");
    let check = pipe
        .pending_checks
        .iter()
        .find(|c| c.word_index == word)
        .expect("pending check");
    let word_from = pipe.frontend.ctc_frame_to_sample(from) as usize;
    let word_to = pipe.frontend.ctc_frame_to_sample(to) as usize;
    assert!(
        check.slice_start_sample <= word_from && check.slice_end_sample >= word_to,
        "slice {}..{} must cover word {word} at {word_from}..{word_to}",
        check.slice_start_sample,
        check.slice_end_sample
    );
}

#[test]
fn second_look_slice_reaches_the_end_of_the_wrong_word_itself() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(20.0));
    let reqs = feed(
        &mut pipe,
        &slow_logits_for(&recited(&ref_idx, 0..9, &[5], &[])),
    );
    assert!(reqs.iter().any(|r| r.word_index == 5), "word 5 is checked");
    assert_slice_covers(&pipe, 5);
}

#[test]
fn second_look_slice_reaches_the_end_of_a_wrong_word_longer_than_the_expected_one() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(20.0));
    // The last sounds of what is said for word 2 match nothing in it.
    let mut said = recited(&ref_idx, 0..2, &[], &[]);
    said.extend_from_slice(ref_idx.primary_form(14));
    let said_until = said.len() as u32 * 5;
    said.extend(recited(&ref_idx, 3..9, &[], &[]));
    let _ = feed(&mut pipe, &slow_logits_for(&said));
    let (_, matched_until) = pipe.aligner.word_frames(2).expect("frames");
    assert!(matched_until + 12 < said_until);
    let check = pipe
        .pending_checks
        .iter()
        .find(|c| c.word_index == 2)
        .expect("pending check");
    assert!(
        check.slice_end_sample >= pipe.frontend.ctc_frame_to_sample(said_until) as usize,
        "the slice ends before the reader finished the word"
    );
}

#[test]
fn second_look_after_a_restart_listens_to_the_new_reading() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(40.0));
    let first = slow_logits_for(&recited(&ref_idx, 0..8, &[], &[]));
    let _ = feed(&mut pipe, &first);
    let first_end = pipe.frontend.ctc_frame_to_sample(pipe.ctc.frames()) as usize;
    let again = slow_logits_for(&recited(&ref_idx, 0..9, &[5], &[]));
    let reqs = feed(&mut pipe, &again);
    assert!(reqs.iter().any(|r| r.word_index == 5), "word 5 is checked");
    assert_slice_covers(&pipe, 5);
    let check = pipe
        .pending_checks
        .iter()
        .find(|c| c.word_index == 5)
        .expect("pending check");
    assert!(check.slice_end_sample > first_end);
}

/// What the second model hears when ayah 1:`ayah` is recited right.
fn judged_as_recited(ref_idx: &ReferenceIndex, ayah: u16) -> (Vec<f32>, u32) {
    let (first, end) = ref_idx.ayah_word_range(1, ayah).expect("ayah");
    let mut heard = vec![0usize; 3];
    for g in first..end {
        if g > first {
            heard.extend([usize::from(judge::WORD), 0]);
        }
        for &letter in ref_idx.letters(g) {
            heard.extend([usize::from(letter), 0]);
        }
    }
    let mut log_probs = Vec::new();
    for &hot in &heard {
        let mut row = vec![-12.0f32; judge::VOCAB];
        row[hot] = -0.01;
        log_probs.extend(row);
    }
    (log_probs, heard.len() as u32)
}

/// The follower doubts a word again that was marked before. When the second look clears it, the reader has read
/// it right this time, so its mark is corrected like that of any word read right the second time.
#[test]
fn a_second_look_that_clears_a_word_read_again_corrects_its_mark() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(60.0));
    let _ = feed(
        &mut pipe,
        &slow_logits_for(&recited(&ref_idx, 0..8, &[5], &[])),
    );
    let _ = pipe.judge_fail_open(5);
    let marks = |pipe: &HifzPipeline| {
        let log = pipe.session.summary().mistake_log;
        log.iter()
            .filter(|m| m.index == 5)
            .map(|m| m.resolved)
            .collect::<Vec<_>>()
    };
    assert_eq!(marks(&pipe), [false], "the first reading is marked");

    let again = feed(
        &mut pipe,
        &slow_logits_for(&recited(&ref_idx, 0..8, &[5], &[])),
    );
    assert!(
        again.iter().any(|r| r.word_index == 5),
        "the follower doubts it again"
    );
    let (log_probs, frames) = judged_as_recited(&ref_idx, 2);
    let _ = pipe.submit_judge_logits(5, &log_probs, frames);

    assert_eq!(pipe.snapshot()[5].status, WordStatus::Revealed);
    assert_eq!(marks(&pipe), [true]);
}

#[test]
fn first_word_is_checked_once_the_reader_has_read_on() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm_at(&voiced_pcm(6.0), 1_000);
    let mut reqs = Vec::new();
    let logits = ctc_logits_for(&recited(&ref_idx, 0..7, &[0], &[]));
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        reqs.extend(pipe.push_ctc_logits_at(chunk, 1_500).judge_requests);
    }
    reqs.extend(pipe.push_pcm_at(&voiced_pcm(0.6), 2_100).judge_requests);
    assert!(
        reqs.iter()
            .any(|r| r.word_index == 0 && r.pass == JudgePass::FirstPass),
        "the reader is past word 0, so its check must not wait 8 s"
    );
}

#[test]
fn an_ayah_is_entered_when_heard_not_when_expected() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 3));
    let _ = pipe.push_pcm(&voiced_pcm(4.0));
    let _ = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 0..4, &[], &[])),
    );
    assert_eq!(pipe.aligner.cursor(), 4);
    assert!(pipe.ayah_entered_s.contains_key(&(1, 1)));
    assert!(!pipe.ayah_entered_s.contains_key(&(1, 2)));
    assert!(pipe.timeline_path.iter().all(|&(_, p)| p.ayah == 1));

    let _ = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 4..8, &[], &[])),
    );
    assert!(pipe.ayah_entered_s.contains_key(&(1, 2)));
}

#[test]
fn borderline_checks_make_way_for_a_hard_suspect_in_a_full_queue() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 7));
    let _ = pipe.push_pcm(&voiced_pcm(16.0));
    let slips = [2u32, 4, 7, 9];
    let reqs = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 0..12, &[], &slips)),
    );
    for w in slips {
        assert!(
            reqs.iter().any(|r| r.word_index == w),
            "word {w} is checked"
        );
        assert!(pipe.aligner.is_soft_held(w), "word {w} is borderline");
    }
    assert_eq!(pipe.pending_judge_count(), CHECK_QUEUE_CAP);

    let reqs = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 12..18, &[14], &[])),
    );
    assert!(reqs.iter().any(|r| r.word_index == 14 && !r.is_added));
    assert_eq!(pipe.pending_judge_count(), CHECK_QUEUE_CAP);
    assert_eq!(pipe.summary().wrong, 0);
    let snap = pipe.snapshot();
    assert_ne!(snap[14].status, WordStatus::Mistake);
    assert_eq!(snap[9].status, WordStatus::Revealed);
    assert!(!pipe.aligner.is_soft_held(9), "the newest one made way");
}

#[test]
fn an_answer_leaves_deferred_checks_for_the_next_audio_step() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm_at(&voiced_pcm(6.0), 1_000);
    let logits = ctc_logits_for(&recited(&ref_idx, 0..8, &[2], &[]));
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits_at(chunk, 1_500);
    }
    let check_id = pipe
        .pending_checks
        .iter()
        .find(|c| c.word_index == 2)
        .expect("pending check")
        .check_id;
    pipe.deferred_checks.push(DeferredJudgeCheck {
        event: MistakeEvent {
            index: 5,
            kind: MistakeKind::Wrong,
            confidence: 0.5,
            start_frame: 40,
            end_frame: 50,
        },
        kind: PendingCheckKind::Word(MistakeKind::Wrong),
        ready_at_sample: 0,
        wait_past_word0: false,
        created_at_ms: 1_500,
    });
    let step = pipe.submit_judge_logits_step_for_check_at(
        2,
        check_id,
        false,
        &vec![-400_000.0; 20 * judge::VOCAB],
        20,
        1_600,
    );
    assert!(step.diff.judge_requests.is_empty());
    assert_eq!(pipe.deferred_checks.len(), 1);

    let next = pipe.push_pcm_at(&voiced_pcm(0.1), 1_700);
    assert!(next.judge_requests.iter().any(|r| r.word_index == 5));
}

#[test]
fn corrupt_padded_look_releases_a_borderline_word() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 3));
    let _ = pipe.push_pcm(&voiced_pcm(8.0));
    let _ = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 0..10, &[], &[7])),
    );
    assert!(pipe.aligner.is_soft_held(7));
    let check = pipe
        .pending_checks
        .iter_mut()
        .find(|c| c.word_index == 7)
        .expect("pending check");
    check.pass = JudgePass::PaddedWord;
    check.first_per_letter = Some(-1.0);
    let diff = pipe.submit_padded_judge_logits(7, &vec![-400_000.0; 20 * judge::VOCAB], 20);
    assert_eq!(diff.summary.wrong, 0);
    assert_eq!(pipe.snapshot()[7].status, WordStatus::Revealed);
    assert!(!pipe.aligner.is_soft_held(7));
}

#[test]
fn free_recitation_locked_at_stop_returns_its_judge_requests() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::new(IdentifyIndex::build(&ref_idx)),
        None,
        Vec::new(),
        false,
        true,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let _ = pipe.push_pcm(&voiced_pcm(12.0));
    // Decoded but not yet searched, so that the lock comes with the stop.
    let (start, end) = ref_idx.passage_range((1, 6), (1, 7)).expect("range");
    let logits = ctc_logits_for(&recited(&ref_idx, start..end, &[start + 5], &[]));
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        pipe.tok_scratch.clear();
        pipe.ctc.push_window(chunk, &mut pipe.tok_scratch);
        pipe.ingest_acquire_tokens();
    }
    assert!(!pipe.is_locked());

    let finished = pipe.finish();
    assert!(pipe.is_locked());
    assert!(!pipe.pending_checks.is_empty());
    for check in &pipe.pending_checks {
        assert!(
            finished
                .judge_requests
                .iter()
                .any(|r| r.check_id == check.check_id),
            "the check of word {} has no request",
            check.word_index
        );
    }
}

#[test]
fn an_unverified_skip_marks_only_its_first_word() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(20.0));
    let mut said = recited(&ref_idx, 0..4, &[], &[]);
    said.extend(recited(&ref_idx, 7..11, &[], &[]));
    let requests = feed(&mut pipe, &slow_logits_for(&said));
    assert!(
        requests.iter().any(|r| r.word_index == 4),
        "the skip is checked"
    );

    let _ = pipe.expire_timed_out_checks(pipe.audio_clock_ms() + CHECK_TIMEOUT_MS);

    let marks = pipe.active_marks();
    assert_eq!(marks.len(), 1, "{marks:?}");
    assert_eq!(
        (marks[0].ayah, marks[0].word, marks[0].kind),
        (2, 0, WordMarkKind::Missed)
    );
    for word in [5, 6] {
        assert_eq!(pipe.snapshot()[word].status, WordStatus::Revealed);
    }
    assert_eq!(pipe.summary().skipped, 1);
}
// @ai-end
