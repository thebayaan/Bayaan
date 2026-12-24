//! Repair regression: v1 openings, added words and skipped passages.

use std::sync::Arc;

use super::*;
use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::HifzPipeline;
use bayaan_hifz::judge::{self, Answer, WORD};
use bayaan_hifz::marks::{WordMarkKind, WordMarkStatus};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::VOCAB_SIZE;

#[test]
fn major3_v1_openings_before_interior_fits_added_insertion_and_skipped_passage() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("ref"));
    let v1 = Arc::new(V1Constants::default());
    let fc = Arc::new(FollowerConstants::default());
    let alts = Arc::new(AlternativesTable::default());

    // ── A. `openingsBefore` (Isti'adha + Basmala) & Interior-Only `Fits` Rule ──
    // Passage starting at 1:2 (`الحمد لله رب العالمين`). Corrupt word 0 (`الحمد`) -> Wrong suspect.
    // Reader actually recited Isti'adha + Basmala + 1:2, so `الحمد` sits past frame 50 (out of reach
    // without `openingsBefore`!). With `openingsBefore`, Pass 1 matches `[ISTIADHA, basmala, 1:2]`
    // cleanly -> `Answer::Fits` on word 0 (non-interior `Wrong`!) -> MUST NOT cancel on Pass 1,
    // MUST proceed to Pass-2 `PaddedWord` (v1 interior-only `fits` rule)!
    let mut pipe_open = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 2),
        (1, 3),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("pipe_open");
    let _ = pipe_open.push_pcm(&voiced_pcm(12.0));
    let (a2_start, a2_end) = ref_idx.ayah_word_range(1, 2).expect("1:2");
    let (a3_start, a3_end) = ref_idx.ayah_word_range(1, 3).expect("1:3");
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut ph_open = Vec::new();
    ph_open.extend_from_slice(wrong_tok); // corrupt word 0 (`الحمد`)
    for g in (a2_start + 1)..a2_end {
        ph_open.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in a3_start..a3_end {
        ph_open.extend_from_slice(ref_idx.primary_form(g));
    }
    // Prepend 140 blank CTC frames (~5.6 s) representing spoken Isti'adha + Basmala audio
    // preceding 1:2 so the slice [0 .. ~8 s] covers the full opening + 1:2 span!
    let mut open_ctc = vec![-12.0f32; 140 * VOCAB_SIZE];
    for f in 0..140 {
        open_ctc[f * VOCAB_SIZE] = -0.01;
    }
    open_ctc.extend(ctc_logits_for(&ph_open));
    let mut saw_w0 = false;
    for chunk in open_ctc.chunks(VOCAB_SIZE * 8) {
        if pipe_open
            .push_ctc_logits(chunk)
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0)
        {
            saw_w0 = true;
        }
    }
    if !saw_w0 {
        saw_w0 = pipe_open
            .finish()
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0);
    }
    assert!(saw_w0, "expected Pass-1 JudgeRequest for word 0");

    // Build Pass-1 judge log-probs speaking Isti'adha + Basmala + 1:2 (word 0 `الحمد` appears well
    // past frame 50, so ONLY `openingsBefore` can locate it!).
    let mut opening_words: Vec<String> = ["اعوذ", "بالله", "من", "الشيطان", "الرجيم"]
        .into_iter()
        .map(str::to_owned)
        .collect();
    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let mut opening_toks = join_words(&opening_words);
    for g in b0..b1 {
        opening_toks.push(WORD);
        opening_toks.extend_from_slice(ref_idx.letters(g));
    }
    for g in a2_start..a2_end {
        opening_toks.push(WORD);
        opening_toks.extend_from_slice(ref_idx.letters(g));
    }
    opening_words.clear();
    let (open_lp, open_frames) = say_tokens(&opening_toks, 101, 2);
    let step_open = pipe_open.submit_judge_logits_step(0, &open_lp, open_frames as u32);
    assert_eq!(
        step_open.answer,
        Answer::Fits,
        "openingsBefore must match Isti'adha + Basmala + 1:2 word 0 cleanly"
    );
    assert!(
        step_open.padded_request.is_some(),
        "v1 interior-only fits rule: Answer::Fits on first-word Wrong MUST proceed to Pass-2 padded look"
    );
    // Pass 2 hears `الحمد` cleanly -> cancels!
    let (p2_open_lp, p2_open_frames) = say_tokens(ref_idx.letters(a2_start), 102, 20);
    let _ = pipe_open.submit_padded_judge_logits(0, &p2_open_lp, p2_open_frames as u32);
    assert_eq!(pipe_open.snapshot()[0].status, WordStatus::Revealed);
    assert_eq!(pipe_open.summary().wrong, 0);

    // A2: Contrast with `Omitted` on word 0 (`الحمد` completely omitted from CTC):
    // `v1/checkMark.ts:249`: `say === 'fits' && (omitted_word || interior)` -> cancels IMMEDIATELY
    // on Pass 1 with NO Pass-2 padded_request!
    let mut pipe_omit0 = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 2),
        (1, 3),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("pipe_omit0");
    let _ = pipe_omit0.push_pcm(&voiced_pcm(4.0));
    let mut ph_omit0 = Vec::new();
    for g in (a2_start + 1)..a2_end {
        ph_omit0.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in a3_start..a3_end {
        ph_omit0.extend_from_slice(ref_idx.primary_form(g));
    }
    let mut saw_omit0 = false;
    for chunk in ctc_logits_for(&ph_omit0).chunks(VOCAB_SIZE * 8) {
        if pipe_omit0
            .push_ctc_logits(chunk)
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0)
        {
            saw_omit0 = true;
        }
    }
    if !saw_omit0 {
        saw_omit0 = pipe_omit0
            .finish()
            .judge_requests
            .iter()
            .any(|r| r.word_index == 0);
    }
    assert!(saw_omit0, "expected Pass-1 JudgeRequest for omitted word 0");
    let mut a2_toks = Vec::new();
    for (i, g) in (a2_start..a2_end).enumerate() {
        if i > 0 {
            a2_toks.push(WORD);
        }
        a2_toks.extend_from_slice(ref_idx.letters(g));
    }
    let (a2_lp, a2_frames) = say_tokens(&a2_toks, 103, 2);
    let omit0_step = pipe_omit0.submit_judge_logits_step(0, &a2_lp, a2_frames as u32);
    assert_eq!(omit0_step.answer, Answer::Fits);
    assert!(
        omit0_step.padded_request.is_none(),
        "Omitted word 0 with Answer::Fits must cancel directly on Pass 1 without Pass 2"
    );
    assert_eq!(pipe_omit0.snapshot()[0].status, WordStatus::Revealed);

    // ── B. `checkAddedMark` (`insertion_score` + `repeatSlack` + `mayOpenWithBasmala`) ──
    let make_added_pipe = || -> (HifzPipeline, u32) {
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
        .expect("added pipe");
        let _ = p.push_pcm(&voiced_pcm(4.0));
        // Insert an unrelated extra word (`يُوَسْوِسُ` from 114:5 word 1, 9 distinct phonemes)
        // strictly between word 1 (`الله`) and word 2 (`الرحمن`).
        let extra_ph = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
        let mut ph = Vec::new();
        ph.extend_from_slice(ref_idx.primary_form(0));
        ph.extend_from_slice(ref_idx.primary_form(1));
        ph.extend_from_slice(extra_ph);
        for g in 2..8u32 {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut added_idx = None;
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            for r in pipe_or_reqs(&mut p, chunk) {
                added_idx = Some(r.word_index);
            }
        }
        if added_idx.is_none() {
            for r in p.finish().judge_requests {
                added_idx = Some(r.word_index);
            }
        }
        (p, added_idx.expect("expected held Added JudgeRequest"))
    };

    fn pipe_or_reqs(p: &mut HifzPipeline, chunk: &[f32]) -> Vec<bayaan_hifz::engine::JudgeRequest> {
        p.push_ctc_logits(chunk).judge_requests
    }

    // B1: Straight-on audio -> `insertion_score.gain < 10.0` -> CANCELLED!
    let (mut p_straight, add_idx) = make_added_pipe();
    assert_eq!(add_idx, 2, "expected Added suspect right before word 2");
    let mut seq_straight = Vec::new();
    for (i, g) in [0u32, 1, 2, 3].into_iter().enumerate() {
        if i > 0 {
            seq_straight.push(WORD);
        }
        seq_straight.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_st, f_st) = say_tokens(&seq_straight, 301, 3);
    let st_step = p_straight.submit_judge_logits_step(add_idx, &lp_st, f_st as u32);
    assert_eq!(st_step.answer, Answer::Fits);
    assert!(p_straight.active_marks().is_empty());

    // B2: Repeated preceding word -> `repeat >= -5.0` -> CANCELLED!
    let (mut p_rep, add_idx_rep) = make_added_pipe();
    let mut seq_rep = Vec::new();
    for (i, g) in [0u32, 1, 1, 2, 3].into_iter().enumerate() {
        if i > 0 {
            seq_rep.push(WORD);
        }
        seq_rep.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_rep, f_rep) = say_tokens(&seq_rep, 302, 3);
    let rep_step = p_rep.submit_judge_logits_step(add_idx_rep, &lp_rep, f_rep as u32);
    assert_eq!(rep_step.answer, Answer::Fits);
    assert!(p_rep.active_marks().is_empty());

    // B3: Genuine unrelated extra word -> `gain >= 10.0 && repeat < -5.0` -> KEPT as Added!
    let (mut p_extra, add_idx_ex) = make_added_pipe();
    let extra_word = judge::tokens_of("العظيم").expect("extra");
    let mut seq_ex = Vec::new();
    seq_ex.extend_from_slice(ref_idx.letters(0));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(1));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(&extra_word);
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(2));
    seq_ex.push(WORD);
    seq_ex.extend_from_slice(ref_idx.letters(3));
    let (lp_ex, f_ex) = say_tokens(&seq_ex, 303, 3);
    let ex_step = p_extra.submit_judge_logits_step(add_idx_ex, &lp_ex, f_ex as u32);
    assert_eq!(ex_step.answer, Answer::Wrong);
    assert!(
        p_extra
            .active_marks()
            .iter()
            .any(|m| m.kind == WordMarkKind::Added && m.status == WordMarkStatus::Mistake),
        "genuine extra word must emit Added mark, got {:?}",
        p_extra.active_marks()
    );
    assert_eq!(
        p_extra.snapshot()[add_idx_ex as usize].status,
        WordStatus::Revealed,
        "confirming Added mark must not overwrite the word's own Revealed status"
    );

    // B4: `mayOpenWithBasmala` auto-cancels an Added suspect before Surah 2:1 word 0 when
    // reciting across 1:7 -> Basmala -> 2:1..=2:2!
    let mut p_basmala = HifzPipeline::new_follow_v1(
        Arc::clone(&ref_idx),
        (1, 7),
        (2, 2),
        false,
        true,
        Arc::clone(&alts),
        Arc::clone(&v1),
        Arc::clone(&fc),
    )
    .expect("p_basmala");
    let _ = p_basmala.push_pcm(&voiced_pcm(6.0));
    let (s1a7_start, s1a7_end) = ref_idx.ayah_word_range(1, 7).expect("1:7");
    let (s2a1_start, s2a1_end) = ref_idx.ayah_word_range(2, 1).expect("2:1");
    let (s2a2_start, s2a2_end) = ref_idx.ayah_word_range(2, 2).expect("2:2");
    let mut ph_bas = Vec::new();
    for g in s1a7_start..s1a7_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    // Insert Basmala (`1:1`) before Surah 2:1!
    for g in b0..b1 {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in s2a1_start..s2a1_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for g in s2a2_start..s2a2_end {
        ph_bas.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&ph_bas).chunks(VOCAB_SIZE * 8) {
        let _ = p_basmala.push_ctc_logits(chunk);
    }
    let _ = p_basmala.finish();
    assert!(
        !p_basmala
            .active_marks()
            .iter()
            .any(|m| m.surah == 2 && m.ayah == 1 && m.word == 0 && m.kind == WordMarkKind::Added),
        "Basmala spoken before Surah 2:1 word 0 must NEVER emit an Added mark"
    );

    // ── C. `checkSkippedMark` (`skip_gain` on contiguous multi-word omitted run) ──
    let make_skipped_pipe = || -> (HifzPipeline, u32) {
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
        .expect("skip pipe");
        let _ = p.push_pcm(&voiced_pcm(5.0));
        // Recite 1:1 (0..4), SKIP words 4 & 5 (`الحمد لله`), recite 6, 7, 8, 9 (`رب العالمين الرحمن الرحيم`).
        let mut ph = Vec::new();
        for g in [0u32, 1, 2, 3, 6, 7, 8, 9] {
            ph.extend_from_slice(ref_idx.primary_form(g));
        }
        let mut req_idx = None;
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            for r in p.push_ctc_logits(chunk).judge_requests {
                if r.word_index == 4 {
                    req_idx = Some(r.word_index);
                }
            }
        }
        if req_idx.is_none() {
            for r in p.finish().judge_requests {
                if r.word_index == 4 {
                    req_idx = Some(r.word_index);
                }
            }
        }
        (
            p,
            req_idx.expect("expected single SkippedPassage JudgeRequest starting at word 4"),
        )
    };

    // C1: True skip (`الرحمن الرحيم` -> `رب العالمين`) -> `skip_gain >= 15.0` -> KEPT (words 4 & 5 Skipped)!
    let (mut p_skip_keep, sk_idx) = make_skipped_pipe();
    let mut seq_skipped = Vec::new();
    for (i, g) in [2u32, 3, 6, 7].into_iter().enumerate() {
        if i > 0 {
            seq_skipped.push(WORD);
        }
        seq_skipped.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_sk, f_sk) = say_tokens(&seq_skipped, 401, 3);
    let sk_keep = p_skip_keep.submit_judge_logits_step(sk_idx, &lp_sk, f_sk as u32);
    assert_eq!(sk_keep.answer, Answer::Absent);
    assert_eq!(p_skip_keep.snapshot()[4].status, WordStatus::Skipped);
    assert_eq!(p_skip_keep.snapshot()[5].status, WordStatus::Skipped);

    // C2: False skip (reader actually said `الرحمن الرحيم الحمد لله`) -> `skip_gain < 15.0` -> CANCELLED!
    let (mut p_skip_cancel, sk_idx2) = make_skipped_pipe();
    let mut seq_said = Vec::new();
    for (i, g) in [2u32, 3, 4, 5].into_iter().enumerate() {
        if i > 0 {
            seq_said.push(WORD);
        }
        seq_said.extend_from_slice(ref_idx.letters(g));
    }
    let (lp_sd, f_sd) = say_tokens(&seq_said, 402, 3);
    let sk_cancel = p_skip_cancel.submit_judge_logits_step(sk_idx2, &lp_sd, f_sd as u32);
    assert_eq!(sk_cancel.answer, Answer::Fits);
    assert_eq!(p_skip_cancel.snapshot()[4].status, WordStatus::Revealed);
    assert_eq!(p_skip_cancel.snapshot()[5].status, WordStatus::Revealed);
    assert_eq!(p_skip_cancel.summary().skipped, 0);
}
