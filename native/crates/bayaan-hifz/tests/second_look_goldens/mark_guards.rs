//! Repair regressions: dismissing marks, mistakes switched off, and stale answers.

use std::sync::Arc;

use super::*;
use bayaan_hifz::aligner::{MistakeKind, WordStatus};
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, JudgePass};
use bayaan_hifz::judge::{Answer, CHECK_TIMEOUT_MS, WORD};
use bayaan_hifz::marks::{WordMarkKind, WordMarkStatus};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::VOCAB_SIZE;

#[test]
fn major4_live_dismiss_mistake_with_kind_separates_added_and_never_marks_corrected() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 1),
        (1, 3),
        false,
        false, // immediate mistake emission so both Added + Wrong coexist on the same passage
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("pipe");

    // Insert unrelated extra word (`يُوَسْوِسُ` from 114:5 word 1, 9 distinct phonemes) before
    // word 2 (followed by clean words 2, 3, 4) AND corrupt word 5 (followed by clean 6..10).
    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut ph = Vec::new();
    ph.extend_from_slice(ref_idx.primary_form(0));
    ph.extend_from_slice(ref_idx.primary_form(1));
    ph.extend_from_slice(extra);
    ph.extend_from_slice(ref_idx.primary_form(2)); // word 2 gets Added mark
    ph.extend_from_slice(ref_idx.primary_form(3));
    ph.extend_from_slice(ref_idx.primary_form(4));
    ph.extend_from_slice(wrong_tok); // word 5 gets Wrong mark
    for g in 6..10u32 {
        ph.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let _ = pipe.finish();

    let marks_before = pipe.active_marks();
    let added_mark = marks_before
        .iter()
        .find(|m| m.kind == WordMarkKind::Added)
        .copied()
        .expect("expected Added mark");
    let wrong_mark = marks_before
        .iter()
        .find(|m| m.kind == WordMarkKind::Wrong)
        .copied()
        .expect("expected Wrong mark");
    let added_passage_idx = pipe
        .snapshot()
        .iter()
        .find(|w| {
            w.surah == added_mark.surah
                && w.ayah == added_mark.ayah
                && w.word_in_ayah == added_mark.word
        })
        .expect("added passage word")
        .index;
    let wrong_passage_idx = pipe
        .snapshot()
        .iter()
        .find(|w| {
            w.surah == wrong_mark.surah
                && w.ayah == wrong_mark.ayah
                && w.word_in_ayah == wrong_mark.word
        })
        .expect("wrong passage word")
        .index;

    // Dismiss ONLY the Added mark with `added = true`:
    // - Must remove Added from active_marks() & summary.mistake_log (NEVER as `.corrected`!)
    // - Must leave the Wrong mark completely untouched!
    let d1 = pipe.dismiss_mistake_with_kind(added_passage_idx, true);
    assert!(
        !pipe
            .active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Added),
        "dismissed Added mark must be omitted from active_marks()"
    );
    assert!(
        pipe.active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Wrong && m.status == WordMarkStatus::Mistake),
        "dismissing Added mark must not touch Wrong mark"
    );
    assert!(
        !d1.summary
            .mistake_log
            .iter()
            .any(|e| e.kind == MistakeKind::Added),
        "dismissed Added mark must not resurrect in summary.mistake_log as resolved/corrected"
    );
    let dismissed_1 = pipe.dismissed_mistakes();
    assert_eq!(dismissed_1.len(), 1);
    assert_eq!(dismissed_1[0].kind, MistakeKind::Added);
    assert!(dismissed_1[0].dismissed && !dismissed_1[0].resolved);

    // Dismiss the Wrong mark with `added = false`:
    // - Must restore status to Revealed, omit from active_marks() and summary.mistake_log,
    //   and record as dismissed=true, resolved=false in dismissed_mistakes().
    let d2 = pipe.dismiss_mistake_with_kind(wrong_passage_idx, false);
    assert!(pipe.active_marks().is_empty());
    assert!(d2.summary.mistake_log.is_empty());
    assert_eq!(d2.summary.wrong, 0);
    assert_eq!(
        pipe.snapshot()[wrong_passage_idx as usize].status,
        WordStatus::Revealed
    );
    let dismissed_2 = pipe.dismissed_mistakes();
    assert_eq!(dismissed_2.len(), 2);
    assert!(dismissed_2.iter().all(|e| e.dismissed && !e.resolved));
}

#[test]
fn r2_major1_check_mistakes_false_suppresses_all_mistakes_marks_and_judge_requests() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());

    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);

    // Recitation containing an Added word before word 2 AND a Wrong word at word 5 (spaced cleanly
    // across 1:1..=1:3 without triggering a false restart onto duplicate 1:1/1:3 `الرحمن الرحيم`).
    let mut ph = Vec::new();
    ph.extend_from_slice(ref_idx.primary_form(0));
    ph.extend_from_slice(ref_idx.primary_form(1));
    ph.extend_from_slice(extra); // added word before word 2
    ph.extend_from_slice(ref_idx.primary_form(2));
    ph.extend_from_slice(ref_idx.primary_form(3));
    ph.extend_from_slice(ref_idx.primary_form(4));
    ph.extend_from_slice(wrong_tok); // wrong word 5
    for g in 6..10u32 {
        ph.extend_from_slice(ref_idx.primary_form(g));
    }
    let logits = ctc_logits_for(&ph);

    // Control: with `check_mistakes = true` and `enable_second_look = false`, this exact stream
    // emits BOTH an Added mark and a Wrong mark!
    {
        let mut ctrl = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            false,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("ctrl");
        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let _ = ctrl.push_ctc_logits(chunk);
        }
        let _ = ctrl.finish();
        assert!(
            ctrl.active_marks()
                .iter()
                .any(|m| m.kind == WordMarkKind::Added),
            "control must detect Added mark"
        );
        assert!(
            ctrl.active_marks()
                .iter()
                .any(|m| m.kind == WordMarkKind::Wrong),
            "control must detect Wrong mark"
        );
    }

    for (hide_text, enable_second_look) in [(true, true), (false, false), (true, false)] {
        let mut pipe = HifzPipeline::new_follow_v1_with_checking(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            hide_text,
            false, // check_mistakes = false ("Check for mistakes" OFF)
            enable_second_look,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("pipe");
        assert!(!pipe.check_mistakes());

        let pcm_step = pipe.push_pcm(&voiced_pcm(3.0));
        assert!(pcm_step.judge_requests.is_empty());

        for chunk in logits.chunks(VOCAB_SIZE * 8) {
            let diff = pipe.push_ctc_logits(chunk);
            assert!(
                diff.judge_requests.is_empty(),
                "check_mistakes=false must emit zero judge_requests"
            );
            assert!(
                diff.new_mistakes.is_empty(),
                "check_mistakes=false must emit zero new_mistakes"
            );
        }
        let fin = pipe.finish();
        assert!(fin.judge_requests.is_empty());
        assert!(fin.new_mistakes.is_empty());
        let fo = pipe.fail_open_all_pending();
        assert!(fo.new_mistakes.is_empty());

        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(pipe.judge_stats().wakes, 0);
        assert_eq!(pipe.judge_stats().failed_open, 0);
        assert!(pipe.active_marks().is_empty());
        assert_eq!(pipe.summary().wrong, 0);
        assert_eq!(pipe.summary().skipped, 0);
        assert!(pipe.summary().mistake_log.is_empty());
        assert!(
            !pipe
                .snapshot()
                .iter()
                .any(|w| matches!(w.status, WordStatus::Mistake | WordStatus::Skipped)),
            "check_mistakes=false must never set Mistake or Skipped on any word"
        );
        assert!(
            pipe.revealed_through().is_some(),
            "check_mistakes=false must still advance forward reveal cursor"
        );
        assert_eq!(pipe.snapshot()[0].status, WordStatus::Revealed);
        assert_eq!(pipe.snapshot()[9].status, WordStatus::Revealed);
    }
}

#[test]
fn r2_major4_coexisting_word_and_added_checks_and_stale_answer_guards() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let alts = Arc::new(AlternativesTable::default());
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());

    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tail = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);

    // Build a helper pipeline that produces BOTH a `Word(Wrong)` check (`is_added == false`) AND
    // an `Added` check (`is_added == true`) on the EXACT SAME `word_index == 2` simultaneously!
    let make_coexisting_word2_pipe = || {
        let mut p = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 3),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("pipe");
        let _ = p.push_pcm(&voiced_pcm(4.0));

        // Word 0 (`بسم`) + Word 1 (`الله`) clean -> >=6-phoneme extra run -> first 2 phonemes of
        // Word 2 (`الرحمن`) + wrong consonants (so word 2 matches < 60% -> Wrong AND detect_added
        // attaches Added right before word 2!) -> Words 3, 4, 5, 6, 7 clean.
        let mut ph = Vec::new();
        ph.extend_from_slice(ref_idx.primary_form(0));
        ph.extend_from_slice(ref_idx.primary_form(1));
        ph.extend_from_slice(extra);
        let w2 = ref_idx.primary_form(2);
        ph.extend_from_slice(&w2[..2.min(w2.len())]);
        ph.extend_from_slice(&wrong_tail[..3.min(wrong_tail.len())]);
        for g in 3..8u32 {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut reqs = Vec::new();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            reqs.extend(p.push_ctc_logits(chunk).judge_requests);
        }
        reqs.extend(p.finish().judge_requests);

        let word_req = reqs
            .iter()
            .find(|r| r.word_index == 2 && !r.is_added)
            .cloned()
            .expect("expected Word Pass-1 JudgeRequest on word 2");
        let added_req = reqs
            .iter()
            .find(|r| r.word_index == 2 && r.is_added)
            .cloned()
            .expect("expected Added Pass-1 JudgeRequest on word 2");
        assert_ne!(word_req.check_id, added_req.check_id);
        assert!(word_req.check_id > 0 && added_req.check_id > 0);
        assert_eq!(p.pending_judge_count(), 2);
        (p, word_req, added_req)
    };

    // ── A. Coexisting `(2, Word)` transitions to Pass-2 `PaddedWord`, then `(2, Added)` Pass-1
    //       submits cleanly without colliding with Pass-2, then `(2, Word)` Pass-2 finishes! ──
    {
        let (mut pipe, word_req, added_req) = make_coexisting_word2_pipe();
        let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
        let step1_word =
            pipe.submit_judge_logits_step_for_check(2, word_req.check_id, false, &p1_lp, p1_frames);
        let padded_req = step1_word
            .padded_request
            .expect("Word check must transition to Pass-2 PaddedWord");
        assert_eq!(padded_req.pass, JudgePass::PaddedWord);
        assert_eq!(padded_req.check_id, word_req.check_id);
        assert!(!padded_req.is_added);
        assert_eq!(pipe.pending_judge_count(), 2);

        // Even a stale duplicate Pass-1 for `word_req.check_id` is now rejected (it is in PaddedWord!).
        let dup_p1 =
            pipe.submit_judge_logits_step_for_check(2, word_req.check_id, false, &p1_lp, p1_frames);
        assert!(dup_p1.padded_request.is_none());
        assert_eq!(pipe.judge_stats().first_passes, 1);

        // Now submit Pass-1 for `added_req` (straight-on reading -> cancels Added) while Word's
        // Pass-2 is still pending!
        let mut seq_straight = Vec::new();
        for (i, g) in [0u32, 1, 2, 3].into_iter().enumerate() {
            if i > 0 {
                seq_straight.push(WORD);
            }
            seq_straight.extend_from_slice(ref_idx.letters(g));
        }
        let (lp_st, f_st) = say_tokens(&seq_straight, 501, 3);
        let step_added = pipe.submit_judge_logits_step_for_check(
            2,
            added_req.check_id,
            true,
            &lp_st,
            f_st as u32,
        );
        assert_eq!(step_added.answer, Answer::Fits);
        assert_eq!(
            pipe.pending_judge_count(),
            1,
            "Word Pass-2 must stay pending after Added Pass-1 finishes"
        );

        // Finally finish Word Pass-2 with expected word (`الرحمن`) -> cancels Word too!
        let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 502, 25);
        let diff2 = pipe.submit_padded_judge_logits_for_check(
            2,
            padded_req.check_id,
            &p2_good_lp,
            p2_good_frames as u32,
        );
        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(diff2.summary.wrong, 0);
        assert!(pipe.active_marks().is_empty());
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
    }

    // ── B. Cross-kind fail-open isolation: failing open `Added` MUST NOT wipe or confirm `Word`! ──
    {
        let (mut pipe, word_req, added_req) = make_coexisting_word2_pipe();
        let fo_added = pipe.judge_fail_open_for_check(2, added_req.check_id, true);
        assert_eq!(
            pipe.pending_judge_count(),
            1,
            "Word check must remain pending when ONLY Added fails open"
        );
        assert_eq!(pipe.judge_stats().failed_open, 1);
        assert_eq!(fo_added.summary.wrong, 0);
        assert_eq!(pipe.active_marks().len(), 1);
        assert_eq!(pipe.active_marks()[0].kind, WordMarkKind::Added);
        assert_ne!(pipe.snapshot()[2].status, WordStatus::Mistake);

        // Now complete `word_req` cleanly as `Answer::Fits` -> cancels Word while keeping Added!
        let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
        let mut seq_a1 = Vec::new();
        for g in a0..a1 {
            if g > a0 {
                seq_a1.push(WORD);
            }
            seq_a1.extend_from_slice(ref_idx.letters(g));
        }
        let (lp_fits, f_fits) = say_tokens(&seq_a1, 503, 4);
        let step_word = pipe.submit_judge_logits_step_for_check(
            2,
            word_req.check_id,
            false,
            &lp_fits,
            f_fits as u32,
        );
        assert_eq!(step_word.answer, Answer::Fits);
        assert_eq!(pipe.pending_judge_count(), 0);
        assert_eq!(pipe.snapshot()[2].status, WordStatus::Revealed);
        assert_eq!(pipe.active_marks().len(), 1);
        assert_eq!(pipe.active_marks()[0].kind, WordMarkKind::Added);
    }

    // ── C. Stale-answer guard ("too late to count") after timeout, dismissal, and restart! ──
    {
        // C1: After 2000ms timeout removes the pending check, late Pass-1 (that would otherwise
        //     trigger Pass-2 or cancel!) and late Pass-2 and late fail-open MUST all be no-ops.
        let mut pipe_to = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
        let expire_at = pipe_to.audio_clock_ms() + CHECK_TIMEOUT_MS;
        let _ = pipe_to.expire_timed_out_checks(expire_at);
        let stats_before = pipe_to.judge_stats();
        assert_eq!(pipe_to.pending_judge_count(), 0);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let (p1_lp, p1_frames) = pass1_neither_moderate_logp(&ref_idx);
        let stale_p1 = pipe_to.submit_judge_logits_step(2, &p1_lp, p1_frames);
        assert!(
            stale_p1.padded_request.is_none(),
            "stale Pass-1 after timeout must NEVER enqueue a phantom Pass-2 request"
        );
        assert!(stale_p1.diff.judge_requests.is_empty());
        assert!(stale_p1.diff.word_updates.is_empty());
        assert_eq!(pipe_to.pending_judge_count(), 0);
        assert_eq!(pipe_to.judge_stats(), stats_before);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let (p2_good_lp, p2_good_frames) = say_tokens(ref_idx.letters(2), 504, 25);
        let stale_p2 = pipe_to.submit_padded_judge_logits(2, &p2_good_lp, p2_good_frames as u32);
        assert!(stale_p2.word_updates.is_empty());
        assert_eq!(pipe_to.judge_stats(), stats_before);
        assert_eq!(pipe_to.snapshot()[2].status, WordStatus::Mistake);

        let stale_fo = pipe_to.judge_fail_open(2);
        assert!(stale_fo.word_updates.is_empty());
        assert_eq!(pipe_to.judge_stats(), stats_before);

        // C2: After live `dismiss_mistake_with_kind(2, false)`, late Pass-1/Pass-2 MUST NOT
        //     resurrect the dismissed word or enqueue phantom Pass-2!
        let mut pipe_dis = setup_suspect_word2(&ref_idx, Arc::clone(&alts));
        let _ = pipe_dis.dismiss_mistake_with_kind(2, false);
        assert_eq!(pipe_dis.pending_judge_count(), 0);
        assert_eq!(pipe_dis.snapshot()[2].status, WordStatus::Revealed);
        let stats_dis = pipe_dis.judge_stats();

        let late_dis_p1 = pipe_dis.submit_judge_logits_step(2, &p1_lp, p1_frames);
        assert!(late_dis_p1.padded_request.is_none());
        assert_eq!(pipe_dis.pending_judge_count(), 0);
        assert_eq!(pipe_dis.judge_stats(), stats_dis);
        assert_eq!(pipe_dis.snapshot()[2].status, WordStatus::Revealed);
        assert!(pipe_dis.active_marks().is_empty());

        // C3: After `AlignEvent::Restart` creates a NEW `check_id` on the same `word_index == 2`,
        //     a stale answer carrying the OLD `check_id` is ignored without touching the new check!
        let mut pipe_rst = HifzPipeline::new_follow_v1(
            Arc::clone(&ref_idx),
            (1, 1),
            (1, 4),
            false,
            true,
            Arc::clone(&alts),
            Arc::clone(&v1),
            Arc::clone(&fc),
        )
        .expect("rst pipe");
        let _ = pipe_rst.push_pcm(&voiced_pcm(5.0));
        let mut attempt1 = Vec::new();
        for g in [0u32, 1, 4, 3, 4, 5, 6, 7, 8] {
            attempt1.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut first_id = None;
        for chunk in ctc_logits_for(&attempt1).chunks(VOCAB_SIZE * 8) {
            for r in pipe_rst.push_ctc_logits(chunk).judge_requests {
                if r.word_index == 2 && !r.is_added {
                    first_id = Some(r.check_id);
                }
            }
        }
        let old_check_id = first_id.expect("first attempt check_id for word 2");

        // Reader restarts from word 0 and again makes a mistake on word 2 -> new `check_id`!
        let mut attempt2 = Vec::new();
        for g in [0u32, 1, 4, 3, 4, 5, 6, 7, 8, 9] {
            attempt2.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut second_id = None;
        let mut saw_restart = false;
        for chunk in ctc_logits_for(&attempt2).chunks(VOCAB_SIZE * 8) {
            let d = pipe_rst.push_ctc_logits(chunk);
            if d.restarted_at.is_some() {
                saw_restart = true;
            }
            for r in d.judge_requests {
                if r.word_index == 2 && !r.is_added {
                    second_id = Some(r.check_id);
                }
            }
        }
        assert!(saw_restart, "expected restart event");
        let new_check_id = second_id.expect("second attempt check_id for word 2");
        assert!(new_check_id > old_check_id);
        assert_eq!(pipe_rst.pending_judge_count(), 1);
        let stats_before_stale = pipe_rst.judge_stats();

        // Submit stale Pass-1 carrying `old_check_id` -> MUST be ignored, leaving `new_check_id` intact!
        let stale_old =
            pipe_rst.submit_judge_logits_step_for_check(2, old_check_id, false, &p1_lp, p1_frames);
        assert!(stale_old.padded_request.is_none());
        assert_eq!(pipe_rst.pending_judge_count(), 1);
        assert_eq!(pipe_rst.judge_stats(), stats_before_stale);

        // Now submit with `new_check_id` -> transitions to Pass 2 cleanly!
        let valid_new =
            pipe_rst.submit_judge_logits_step_for_check(2, new_check_id, false, &p1_lp, p1_frames);
        let p2_req = valid_new
            .padded_request
            .expect("new_check_id Pass-1 must emit Pass-2 request");
        assert_eq!(p2_req.check_id, new_check_id);
    }
}
