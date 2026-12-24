//! End-to-end Milestone 3 UniFFI contract tests for `FfiHifzEngine` and `BayaanEngine`:
//! - Packed little-endian `Vec<u8>` PCM (`i16` LE), fbank (`f32` LE), CTC logits (`f32` LE),
//!   and 2-pass `secondLook` judge logits (`f32` LE) round-trips
//! - Full 2-pass `secondLook` (`submit_judge_logits_step_le` -> Pass-2 `PaddedWord` ->
//!   `submit_padded_judge_logits_le`, `tick_judge_timeouts_le`, `judge_stats`, `dismiss_mistake`)
//! - `drain_tail_windows` recovering trailing ~360 ms speech + idempotency
//! - Whole-Quran `Identify` ("Which Ayah?") & `Practice` (`structural: correction` + retry loop)
//! - Single-boolean `set_hide_text`, `revealed_through`, `check_auto_page_turn` (page 1 -> 2),
//!   `hifz_mark_at_char`, interruption lifecycle, `RecitationLog` v4 & analytics summary, and
//!   `tilawa_asset_manifest`.

#![deny(clippy::unwrap_used)]

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiHifzEngine, FfiHifzJudgePass, FfiHifzLifecycleState,
    FfiHifzLineWordCharSpan, FfiHifzStopReason, FfiHifzWordMark, FfiHifzWordMarkKind,
    FfiHifzWordMarkStatus, FfiHifzWordStatus, FfiHifzWordVisibility, FfiIdentifyConfig,
    FfiIdentifyStatus, FfiPracticeMode, FfiPracticeOutcome, FfiPracticeTarget,
    FfiTilawaEngineVersion, hifz_mark_at_char,
};
use bayaan_hifz::fbank::{NUM_BINS, SAMPLE_RATE};
use bayaan_hifz::judge::{self, CHECK_TIMEOUT_MS, VOCAB as JUDGE_VOCAB, WORD as JUDGE_WORD};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE};
use bayaan_models::{
    MushafScript, RecitationMistakeKind, RecitationPurpose, RecitationTakeAyah,
    RecitationTakeRecord, RecitationWordResult, RecitationWordResultKind,
};

const REF_MINI: &[u8] = include_bytes!("../../bayaan-hifz/tests/fixtures/ref-mini.json");

fn encode_i16_le(samples: &[i16]) -> Vec<u8> {
    let mut out = Vec::with_capacity(samples.len() * 2);
    for &s in samples {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

fn encode_f32_le(values: &[f32]) -> Vec<u8> {
    let mut out = Vec::with_capacity(values.len() * 4);
    for &v in values {
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

fn ambient_silence_le(ms: usize) -> Vec<u8> {
    let samples = vec![0i16; (SAMPLE_RATE * ms) / 1_000];
    encode_i16_le(&samples)
}

fn speech_pcm_le(ms: usize) -> Vec<u8> {
    let n = (SAMPLE_RATE * ms) / 1_000;
    let samples: Vec<i16> = (0..n)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let v = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                + 0.10 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
            (v * 32_767.0) as i16
        })
        .collect();
    encode_i16_le(&samples)
}

fn tilawa_logits_for(tokens: &[u8]) -> (Vec<u8>, u32) {
    let mut seq = Vec::with_capacity(tokens.len() * 3 + 4);
    seq.push(BLANK);
    seq.push(BLANK);
    for &t in tokens {
        seq.push(t);
        seq.push(t);
        seq.push(BLANK);
    }
    seq.push(BLANK);
    seq.push(BLANK);
    let mut flat = vec![-12.0f32; seq.len() * VOCAB_SIZE];
    for (f, &tok) in seq.iter().enumerate() {
        flat[f * VOCAB_SIZE + usize::from(tok)] = -0.02;
    }
    (encode_f32_le(&flat), seq.len() as u32)
}

fn ayah_phonemes(ref_idx: &ReferenceIndex, ayahs: &[(u16, u16)]) -> Vec<u8> {
    let mut out = Vec::new();
    for &(s, a) in ayahs {
        let idx = ref_idx.ayah_index(s, a).expect("ayah exists");
        let (_, _, fw, wc) = ref_idx.ayah_meta(idx).expect("ayah meta");
        for off in 0..u32::from(wc) {
            out.extend_from_slice(ref_idx.primary_form(fw + off));
        }
    }
    out
}

fn judge_logits_for_tokens(tokens: &[u8]) -> (Vec<u8>, u32) {
    let mut seq = vec![0usize; 3];
    for &t in tokens {
        seq.push(usize::from(t));
        seq.push(usize::from(t));
        seq.push(0);
    }
    seq.extend([0, 0, 0]);
    let mut flat = vec![-12.0f32; seq.len() * JUDGE_VOCAB];
    for (f, &tok) in seq.iter().enumerate() {
        flat[f * JUDGE_VOCAB + tok] = -0.01;
    }
    (encode_f32_le(&flat), seq.len() as u32)
}

#[test]
fn ffi_two_pass_second_look_drain_tail_and_packed_le_validation() {
    let ref_idx = ReferenceIndex::from_json_bytes(REF_MINI).expect("parse ref-mini");
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("new engine");

    // Load alternatives & constants JSON through FFI (matching real `secondLook/alternatives.json` schema).
    let slots = engine
        .load_second_look_alternatives_json(
            r#"{"letters":"الرحيم","lists":"0","ayat":[",,1,"]}"#.to_owned(),
        )
        .expect("load alternatives");
    assert_eq!(slots, 4);
    engine
        .load_follower_constants_json(
            r#"{"secondJudge":{"pass2PerLetter":-6.0,"cancelInnerGap":-3.34,"leastLetters":3}}"#
                .to_owned(),
            r#"{"license":"NPL-1.2"}"#.to_owned(),
        )
        .expect("load constants");

    let snap = engine
        .start_follow_session_v1(1, 1, 1, 2, false, true, true)
        .expect("start follow v1");
    assert_eq!(snap.len(), 8);
    assert!(
        snap.iter()
            .all(|w| w.visibility == FfiHifzWordVisibility::Visible),
        "hide_text=false must show every word"
    );

    // Invalid odd byte length for packed i16 LE / f32 LE must return clean error (no panic).
    assert!(engine.feed_pcm_chunk_le(vec![1, 2, 3]).is_err());
    assert!(engine.feed_ctc_logits_le(vec![1, 2, 3], 1, 38).is_err());
    assert!(engine.feed_ctc_logits_le(vec![0; 16], 1, 31).is_err());

    // Push ambient silence + 3 s voiced speech so the ring buffer has word 2 and the 0.48 s hold after
    // it for Pass-1 & Pass-2 slicing.
    let _ = engine
        .feed_pcm_chunk_le(ambient_silence_le(400))
        .expect("silence");
    let pcm_step = engine
        .feed_pcm_chunk_le(speech_pcm_le(3_000))
        .expect("speech");
    assert!(pcm_step.window_count >= 2);
    assert_eq!(
        pcm_step.fbank_windows_f32_le.len(),
        pcm_step.window_count as usize * 45 * NUM_BINS * 4
    );

    // Push 360ms tail speech and drain tail windows across FFI (verify idempotency too).
    let _ = engine.feed_pcm_chunk_le(speech_pcm_le(360)).expect("tail");
    let tail = engine.drain_tail_windows().expect("drain tail");
    assert!(tail.window_count >= 1);
    assert_eq!(
        tail.fbank_windows_f32_le.len(),
        tail.window_count as usize * 45 * NUM_BINS * 4
    );
    let tail_again = engine.drain_tail_windows().expect("drain idempotent");
    assert_eq!(tail_again.window_count, 0);

    // Substitute word 2 (`الرحمن`) with word 4 (`الحمد`) so aligner holds word 2 for 2-pass judge!
    let mut wrong_toks = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        wrong_toks.extend_from_slice(ref_idx.primary_form(g));
    }
    let (logits_le, frames) = tilawa_logits_for(&wrong_toks);
    let mut pass1_req = None;
    for chunk in logits_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let diff = engine
            .feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("feed ctc");
        if let Some(req) = diff.judge_requests.into_iter().find(|r| r.word_index == 2) {
            pass1_req = Some(req);
        }
    }
    let req1 = pass1_req.expect("must emit Pass-1 judge request for word 2");
    assert_eq!(req1.pass, FfiHifzJudgePass::FirstPass);
    assert_eq!(req1.timeout_ms, CHECK_TIMEOUT_MS);
    assert!(req1.fbank_frames >= 16);
    assert_eq!(
        req1.fbank_f32_le.len(),
        req1.fbank_frames as usize * NUM_BINS * 4
    );

    // Pass 1 judge logits say the expected ayah 1:1 with ONE inner letter perturbed on word 2 ->
    // `per_letter > -6.0` and word 2 (`الرحمن`) has >= 3 letters -> MUST trigger Pass 2 `PaddedWord`!
    let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("1:1 range");
    let mut p1_tokens = Vec::new();
    for g in a0..a1 {
        if g > a0 {
            p1_tokens.push(JUDGE_WORD);
        }
        let letters = ref_idx.letters(g);
        if g == 2 && letters.len() >= 4 {
            let mut perturbed = letters.to_vec();
            // Swap one inner letter (not first/last) so Pass-1 per_letter is slightly negative (> -6.0).
            perturbed[2] = if perturbed[2] == 2 { 3 } else { 2 };
            p1_tokens.extend(perturbed);
        } else {
            p1_tokens.extend_from_slice(letters);
        }
    }
    let (p1_le, p1_frames) = judge_logits_for_tokens(&p1_tokens);
    let step1 = engine
        .submit_judge_logits_step_le(2, p1_le, p1_frames)
        .expect("submit pass 1");
    let req2 = step1
        .padded_request
        .expect("Pass 1 with per_letter > -6.0 on >=3-letter word must request Pass 2 PaddedWord");
    assert_eq!(req2.pass, FfiHifzJudgePass::PaddedWord);
    assert_eq!(req2.word_index, 2);
    assert!(req2.fbank_frames >= 16);
    assert_eq!(
        req2.fbank_f32_le.len(),
        req2.fbank_frames as usize * NUM_BINS * 4
    );

    // Submit clean Pass-2 padded logits saying the exact expected word (`الرحمن`) ->
    // `inner_gap > -3.34` -> cancels false-positive mark and reveals word 2!
    let mut p2_tokens = vec![JUDGE_WORD];
    p2_tokens.extend_from_slice(ref_idx.letters(2));
    p2_tokens.push(JUDGE_WORD);
    let (p2_le, p2_frames) = judge_logits_for_tokens(&p2_tokens);
    let diff2 = engine
        .submit_padded_judge_logits_le(2, p2_le, p2_frames)
        .expect("submit pass 2");
    assert_eq!(diff2.summary.wrong, 0);
    let stats = engine.judge_stats().expect("judge stats");
    assert!(stats.first_passes >= 1);
    assert!(stats.padded_looks >= 1);
    assert!(stats.cancelled >= 1);
    assert_eq!(stats.pending_count, 0);

    // Also test timeout tick & fail_open_all_pending cleanly (no-op when pending == 0).
    let _ = engine
        .tick_judge_timeouts_le(10_000)
        .expect("tick timeouts");
    let _ = engine
        .fail_open_all_pending_judges_le()
        .expect("fail open pending");

    let _ = frames;
    let _ = engine.finish_session_le().expect("finish session");
}

#[test]
fn ffi_identify_and_practice_streaming_with_retry_and_structural_flags() {
    let ref_idx = ReferenceIndex::from_json_bytes(REF_MINI).expect("ref");
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");

    // 1. Identify ("Which Ayah?") works directly without starting any passage HifzPipeline!
    engine
        .start_identify_session(FfiIdentifyConfig {
            hint_surah: None,
            hint_ayah: None,
            timeout_ms: 20_000,
            engine_version: FfiTilawaEngineVersion::V1,
        })
        .expect("start identify");
    let _ = engine
        .identify_feed_pcm_chunk_le(ambient_silence_le(400))
        .expect("silence");
    let id_pcm = engine
        .identify_feed_pcm_chunk_le(speech_pcm_le(900))
        .expect("speech");
    assert!(id_pcm.window_count >= 1);
    let _ = engine.identify_drain_tail_windows().expect("id tail");

    let toks_112_1 = ayah_phonemes(&ref_idx, &[(112, 1)]);
    let (id_logits_le, id_frames) = tilawa_logits_for(&toks_112_1);
    let id_upd = engine
        .identify_feed_ctc_logits_le(id_logits_le, id_frames, VOCAB_SIZE as u32)
        .expect("id ctc");
    assert_eq!(id_upd.status, FfiIdentifyStatus::Found);
    assert_eq!(id_upd.matched.map(|v| (v.surah, v.ayah)), Some((112, 1)));
    assert!(!id_upd.verse_candidates.is_empty());
    assert!(id_upd.word_progress.is_some());

    let id_sum = engine.finish_identify_session().expect("finish identify");
    assert_eq!(id_sum.status, FfiIdentifyStatus::Found);
    assert_eq!(id_sum.engine_version, FfiTilawaEngineVersion::V1);

    // 2. Practice (`Correction` mode with `structural: true` skippedAyah + retry loop).
    let practice_snap = engine
        .start_practice_session(FfiPracticeTarget {
            from_surah: Some(1),
            from_ayah: Some(1),
            to_surah: Some(1),
            to_ayah: Some(4),
            mode: FfiPracticeMode::Correction,
            accept: Vec::new(),
            timeout_ms: 25_000,
            dismissed_flag_keys: Vec::new(),
            engine_version: FfiTilawaEngineVersion::V1,
        })
        .expect("start practice");
    assert!(!practice_snap.is_empty());

    let _ = engine
        .practice_feed_pcm_chunk_le(ambient_silence_le(400))
        .expect("p silence");
    let p_step = engine
        .practice_feed_pcm_chunk_le(speech_pcm_le(800))
        .expect("p speech");
    assert!(p_step.window_count >= 1);
    let _ = engine.practice_drain_tail_windows().expect("p tail");

    // Attempt 1: recite 1:1, skip 1:2, recite 1:3 + 1:4 -> Flagged with `skippedAyah`.
    let skipped = ayah_phonemes(&ref_idx, &[(1, 1), (1, 3), (1, 4)]);
    let (skip_le, _) = tilawa_logits_for(&skipped);
    for chunk in skip_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let _ = engine
            .practice_feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("p ctc");
    }
    let p_sum1 = engine.finish_practice_session().expect("finish p1");
    assert_eq!(p_sum1.attempt, 1);
    assert_eq!(p_sum1.outcome, FfiPracticeOutcome::Flagged);
    assert!(p_sum1.flags.iter().any(|f| f.shown_kind == "skippedAyah"));

    // Retry Attempt 2: recite 1:1..=1:4 cleanly -> Clean!
    let retry_snap = engine.practice_retry_attempt().expect("retry");
    assert_eq!(retry_snap.len(), practice_snap.len());
    let clean = ayah_phonemes(&ref_idx, &[(1, 1), (1, 2), (1, 3), (1, 4)]);
    let (clean_le, _) = tilawa_logits_for(&clean);
    for chunk in clean_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let _ = engine
            .practice_feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("p2 ctc");
    }
    let p_sum2 = engine.finish_practice_session().expect("finish p2");
    assert_eq!(p_sum2.attempt, 2);
    assert_eq!(p_sum2.outcome, FfiPracticeOutcome::Clean);
    assert!(p_sum2.flags.is_empty());
}

#[test]
fn ffi_reveal_auto_page_turn_mark_at_char_lifecycle_and_recitation_log_v4() {
    let ref_idx = ReferenceIndex::from_json_bytes(REF_MINI).expect("ref");
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");

    // Cross-surah passage 1:6..=2:2 spans Madani Page 1 (Al-Fatiha) -> Page 2 (Al-Baqarah 2:1)!
    let snap = engine
        .start_follow_session_v1(1, 6, 2, 2, true, false, true)
        .expect("start cross-surah");
    assert!(
        snap.iter()
            .all(|w| w.visibility == FfiHifzWordVisibility::Hidden)
    );
    assert!(!engine.is_word_revealed(1, 6, 1).expect("not revealed"));

    // Single-boolean `set_hide_text(false)` reveals ALL words!
    let _ = engine.set_hide_text(false).expect("show text");
    assert!(engine.is_word_revealed(2, 2, 1).expect("all visible"));
    let _ = engine.set_hide_text(true).expect("hide text");

    // Auto page-turn: start on page 1, recite 1:6, 1:7, 2:1 -> cursor crosses onto page 2!
    engine.set_current_mushaf_page(1).expect("set page 1");
    let toks = ayah_phonemes(&ref_idx, &[(1, 6), (1, 7), (2, 1)]);
    let (logits_le, _) = tilawa_logits_for(&toks);
    for chunk in logits_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let _ = engine
            .feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("feed cross-page");
    }
    let turn = engine
        .check_auto_page_turn(MushafScript::Madani1405)
        .expect("check page turn")
        .expect("reciting into 2:1 must trigger auto page-turn from page 1 -> 2");
    assert_eq!(turn.from_page, 1);
    assert_eq!(turn.to_page, 2);
    assert_eq!(turn.surah, 2);

    // Calling `check_auto_page_turn` again on the same page does not re-fire.
    assert!(
        engine
            .check_auto_page_turn(MushafScript::Madani1405)
            .expect("no repeat turn")
            .is_none()
    );

    // `revealed_through` cursor advanced monotonically into surah 2.
    let rt = engine
        .revealed_through()
        .expect("revealed_through")
        .expect("some cursor");
    assert_eq!(rt.surah, 2);

    // Interruption / hold / watchdog transitions across FFI.
    assert_eq!(
        engine.session_lifecycle_state().expect("state"),
        FfiHifzLifecycleState::Listening
    );
    assert!(engine.hold_session().expect("hold"));
    assert_eq!(
        engine.session_lifecycle_state().expect("held"),
        FfiHifzLifecycleState::Held
    );
    assert!(engine.release_session(5_000).expect("release"));
    assert!(engine.on_interruption_began(6_000).expect("interrupt"));
    assert_eq!(
        engine.session_lifecycle_state().expect("paused"),
        FfiHifzLifecycleState::Paused
    );
    assert_eq!(
        engine.on_interruption_ended(10_000, true).expect("resume"),
        None
    );
    assert_eq!(
        engine.check_watchdog(14_000).expect("mic silent"),
        Some(FfiHifzStopReason::MicSilent)
    );

    // `hifz_mark_at_char` top-level UniFFI helper.
    let spans = vec![FfiHifzLineWordCharSpan {
        start_char: 5,
        word_end_char: 9,
        surah: 1,
        ayah: 1,
        word_position_1based: 2,
    }];
    let added_mark = FfiHifzWordMark {
        surah: 1,
        ayah: 1,
        word: 1,
        total_words: 4,
        kind: FfiHifzWordMarkKind::Added,
        status: FfiHifzWordMarkStatus::Mistake,
        since_ms: 1_000,
    };
    let wrong_mark = FfiHifzWordMark {
        kind: FfiHifzWordMarkKind::Wrong,
        ..added_mark
    };
    assert_eq!(
        hifz_mark_at_char(spans.clone(), 4, vec![added_mark, wrong_mark]),
        Some(added_mark)
    );
    assert_eq!(
        hifz_mark_at_char(spans, 7, vec![added_mark, wrong_mark]),
        Some(wrong_mark)
    );

    // `BayaanEngine` `RecitationLog` v4 + `get_recitation_analytics_summary` + `tilawa_asset_manifest`.
    let core = BayaanEngine::new(BayaanEngineConfig::default()).expect("new BayaanEngine");
    let manifest = core.tilawa_asset_manifest("/app/Documents".to_owned());
    assert_eq!(manifest.v1_model.expected_bytes, Some(67_805_289));
    assert_eq!(
        manifest.v1_model.expected_sha256.as_deref(),
        Some("755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a")
    );
    assert_eq!(manifest.v1_reference.expected_bytes, Some(8_517_218));
    assert_eq!(
        manifest.v1_reference.expected_sha256.as_deref(),
        Some("e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37")
    );
    assert_eq!(manifest.second_look_model.expected_bytes, Some(36_081_762));
    assert_eq!(
        manifest.second_look_model.expected_sha256.as_deref(),
        Some("88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0")
    );

    let saved = core
        .log_recitation_take_v4(RecitationTakeRecord {
            id: "ffi-take-1".to_owned(),
            purpose: RecitationPurpose::Follow,
            started_at_ms: 100_000,
            ended_at_ms: 120_000,
            hidden: true,
            stop_reason: "user".to_owned(),
            expected_json: None,
            ayat: vec![RecitationTakeAyah {
                surah: 1,
                ayah: 1,
                confidence: Some(0.95),
            }],
            flags: Vec::new(),
            peeks: Vec::new(),
            stalls: Vec::new(),
            words: vec![
                RecitationWordResult {
                    take_id: "ffi-take-1".to_owned(),
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: RecitationWordResultKind::Mistake,
                    kind: Some(RecitationMistakeKind::Wrong),
                    hidden: true,
                    at_ms: 105_000,
                    added: false,
                },
                RecitationWordResult {
                    take_id: "ffi-take-1".to_owned(),
                    surah: 1,
                    ayah: 1,
                    word: 2,
                    result: RecitationWordResultKind::Mistake,
                    kind: Some(RecitationMistakeKind::Added),
                    hidden: true,
                    at_ms: 105_100,
                    added: true,
                },
            ],
        })
        .expect("log take");
    assert!(saved);

    // Dismiss ONLY `added: true` across FFI -> `added: false` remains open!
    assert!(
        core.dismiss_recitation_word("ffi-take-1".to_owned(), 1, 1, 2, true)
            .expect("dismiss added")
    );
    let open_mistakes = core
        .list_recitation_mistakes(false, None)
        .expect("open mistakes");
    assert_eq!(open_mistakes.len(), 1);
    assert!(!open_mistakes[0].added);

    let analytics = core
        .get_recitation_analytics_summary(None)
        .expect("analytics");
    assert_eq!(analytics.total_takes, 1);
    assert_eq!(analytics.total_duration_ms, 20_000);
    assert_eq!(analytics.mistake_words, 1);
    assert_eq!(analytics.dismissed_words, 1);

    // Verify FfiHifzWordStatus & judge constants imported cleanly.
    assert_ne!(FfiHifzWordStatus::Mistake, FfiHifzWordStatus::Revealed);
    assert_eq!(judge::CHECK_QUEUE_CAP, 4);
    assert_eq!(judge::V1_SETTLE_CHECKS_MS, 3_000);
}

#[test]
fn ffi_blocker2_clock_alignment_blocker5_final_word_settle_major4_dismiss_and_tracking_retry() {
    let ref_idx = ReferenceIndex::from_json_bytes(REF_MINI).expect("ref");
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");

    // ── 1. BLOCKER-2: 2-second hold & interruption must NEVER cause false MicSilent or
    //       immediate CHECK_TIMEOUT_MS fail-open when resumed PCM arrives! ──
    let _ = engine
        .start_follow_session_v1(1, 1, 1, 3, false, true, true)
        .expect("start follow");
    let _ = engine
        .feed_pcm_chunk_le_at(ambient_silence_le(400), 400)
        .expect("silence");
    let _ = engine
        .feed_pcm_chunk_le_at(speech_pcm_le(4_600), 5_000)
        .expect("speech 5s");

    // Hold for 2.0 seconds (wall clock advances 5_000 -> 7_000 while audio stays at 5_000!).
    assert!(engine.hold_session().expect("hold"));
    assert_eq!(
        engine.session_lifecycle_state().expect("state"),
        FfiHifzLifecycleState::Held
    );
    assert!(engine.release_session(7_000).expect("release at 7s"));
    assert_eq!(
        engine.session_lifecycle_state().expect("state"),
        FfiHifzLifecycleState::Listening
    );

    // Resumed PCM via EXISTING `feed_pcm_chunk_le` (no explicit timestamp) MUST stamp wall clock
    // >= 7_000 (NOT audio_clock_ms == 5_200!), so watchdog at 7_500 stays healthy!
    let _ = engine
        .feed_pcm_chunk_le(speech_pcm_le(200))
        .expect("resumed pcm");
    assert_eq!(
        engine.check_watchdog(7_500).expect("watchdog at 7.5s"),
        None,
        "post-hold resumed PCM must NOT trigger false MicSilent"
    );

    // Emit a suspect AFTER the hold at wall clock ~7_500 ms.
    let mut wrong_toks = Vec::new();
    for g in [0u32, 1, 4, 3, 4, 5, 6, 7] {
        wrong_toks.extend_from_slice(ref_idx.primary_form(g));
    }
    let (wrong_le, _) = tilawa_logits_for(&wrong_toks);
    for chunk in wrong_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let _ = engine
            .feed_ctc_logits_le_at(chunk.to_vec(), f, VOCAB_SIZE as u32, 7_500)
            .expect("feed ctc");
    }
    assert_eq!(engine.judge_stats().expect("stats").pending_count, 1);

    // At 9_000 ms (~1_500 ms after 7_500, even though 9_000 - audio_clock(5_200) == 3_800 ms >> 2_000 ms!),
    // the check MUST NOT time out!
    let tick_ok = engine.tick_judge_timeouts_le(9_000).expect("tick at 9s");
    assert!(tick_ok.new_mistakes.is_empty());
    assert_eq!(engine.judge_stats().expect("stats").pending_count, 1);

    // At 9_600 ms (>= 2_000 ms after 7_500), it MUST time out and fail open!
    let tick_to = engine.tick_judge_timeouts_le(9_600).expect("tick at 9.6s");
    assert_eq!(tick_to.summary.wrong, 1);
    assert_eq!(engine.judge_stats().expect("stats").pending_count, 0);

    // True mic silence (> 3_000 ms with zero PCM) MUST still trigger MicSilent!
    assert_eq!(
        engine.check_watchdog(11_000).expect("true mic silent"),
        Some(FfiHifzStopReason::MicSilent)
    );

    // ── 2. BLOCKER-5: Wrong FINAL word with enable_second_look=true -> finish_session_le emits
    //       Pass-1 JudgeRequest -> fail_open_all_pending_judges_le AFTER finish never drops it! ──
    let _ = engine
        .start_follow_session_v1(1, 1, 1, 1, false, true, true)
        .expect("start 1:1");
    let _ = engine
        .feed_pcm_chunk_le(ambient_silence_le(400))
        .expect("sil");
    let _ = engine.feed_pcm_chunk_le(speech_pcm_le(2_000)).expect("sp");
    let unrelated = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut wrong_last = Vec::new();
    for g in [0u32, 1, 2] {
        wrong_last.extend_from_slice(ref_idx.primary_form(g));
    }
    wrong_last.extend_from_slice(unrelated);
    let (wl_le, _) = tilawa_logits_for(&wrong_last);
    for chunk in wl_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let _ = engine
            .feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("feed final wrong");
    }
    let _ = engine.drain_tail_windows().expect("drain tail");
    let finished = engine.finish_session_le().expect("finish session");
    assert!(
        finished
            .judge_requests
            .iter()
            .any(|r| r.word_index == 3 && r.pass == FfiHifzJudgePass::FirstPass),
        "finish_session_le must emit Pass-1 JudgeRequest for wrong final word 3"
    );
    let fo = engine
        .fail_open_all_pending_judges_le()
        .expect("fail open after finish");
    assert_eq!(fo.summary.wrong, 1);
    let final_marks = engine.active_marks().expect("active marks");
    assert!(
        final_marks.iter().any(|m| m.surah == 1
            && m.ayah == 1
            && m.word == 3
            && m.kind == FfiHifzWordMarkKind::Wrong),
        "wrong final word must appear in active_marks after finish -> fail_open"
    );

    // ── 3. MAJOR-4: dismiss_mistake_with_kind omits dismissed mark from active_marks &
    //       summary.mistake_log (NEVER as `.corrected`) and exposes it via dismissed_mistakes()! ──
    let after_dismiss = engine
        .dismiss_mistake_with_kind(3, false)
        .expect("dismiss regular word 3");
    assert!(engine.active_marks().expect("marks").is_empty());
    assert!(after_dismiss.summary.mistake_log.is_empty());
    assert_eq!(after_dismiss.summary.wrong, 0);
    let dismissed = engine.dismissed_mistakes().expect("dismissed mistakes");
    assert_eq!(dismissed.len(), 1);
    assert_eq!(dismissed[0].index, 3);
    assert!(dismissed[0].dismissed && !dismissed[0].resolved);

    // ── 4. MAJOR-7 helper: Tracking-mode practice_retry_attempt increments attempt cleanly! ──
    let track_snap = engine
        .start_practice_session(FfiPracticeTarget {
            from_surah: None,
            from_ayah: None,
            to_surah: None,
            to_ayah: None,
            mode: FfiPracticeMode::Tracking,
            accept: vec![bayaan_ffi::FfiHifzVerseRef {
                surah: 112,
                ayah: 1,
            }],
            timeout_ms: 25_000,
            dismissed_flag_keys: Vec::new(),
            engine_version: FfiTilawaEngineVersion::V1,
        })
        .expect("start tracking practice");
    assert!(track_snap.is_empty());
    assert_eq!(engine.practice_attempt().expect("attempt 1"), 1);
    let retry_snap = engine.practice_retry_attempt().expect("retry tracking");
    assert!(retry_snap.is_empty());
    assert_eq!(engine.practice_attempt().expect("attempt 2"), 2);
}

#[test]
fn ffi_r2_major1_check_mistakes_off_and_major4_check_id_discrimination_and_stale_guard() {
    let ref_idx = ReferenceIndex::from_json_bytes(REF_MINI).expect("ref");
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");

    // ── 1. MAJOR-1: `check_mistakes = false` via `start_follow_session_v1` tracks/reveals words
    //       normally with ZERO judge requests, ZERO mistakes, ZERO active_marks! ──
    let snap = engine
        .start_follow_session_v1(1, 1, 1, 3, true, true, false)
        .expect("start follow with check_mistakes=false");
    assert!(!snap.is_empty());
    assert!(!engine.is_check_mistakes().expect("is_check_mistakes"));

    let _ = engine
        .feed_pcm_chunk_le_at(ambient_silence_le(400), 400)
        .expect("sil");
    let _ = engine
        .feed_pcm_chunk_le_at(speech_pcm_le(2_400), 2_800)
        .expect("speech");

    let extra = ref_idx.primary_form(ref_idx.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = ref_idx.primary_form(ref_idx.ayah_word_range(112, 3).expect("112:3").0);
    let mut bad_recitation = Vec::new();
    bad_recitation.extend_from_slice(ref_idx.primary_form(0));
    bad_recitation.extend_from_slice(ref_idx.primary_form(1));
    bad_recitation.extend_from_slice(wrong_tok); // wrong word 2
    bad_recitation.extend_from_slice(ref_idx.primary_form(3));
    bad_recitation.extend_from_slice(extra); // extra word before word 4
    for g in 4..8u32 {
        bad_recitation.extend_from_slice(ref_idx.primary_form(g));
    }
    let (bad_le, _) = tilawa_logits_for(&bad_recitation);
    for chunk in bad_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        let diff = engine
            .feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
            .expect("feed ctc");
        assert!(diff.judge_requests.is_empty());
        assert!(diff.new_mistakes.is_empty());
    }
    let fin = engine.finish_session_le().expect("finish");
    assert!(fin.judge_requests.is_empty());
    assert!(fin.new_mistakes.is_empty());
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
    assert!(fin.summary.mistake_log.is_empty());
    assert!(engine.active_marks().expect("marks").is_empty());
    assert_eq!(engine.judge_stats().expect("stats").wakes, 0);
    assert!(!engine.snapshot().expect("snap").iter().any(|w| matches!(
        w.status,
        FfiHifzWordStatus::Mistake | FfiHifzWordStatus::Skipped
    )));
    assert!(engine.revealed_through().expect("revealed").is_some());

    // ── 2. MAJOR-4: Coexisting `(2, Word)` + `(2, Added)` over UniFFI with `check_id` & `is_added`,
    //       isolated fail-open, and stale-answer rejection after resolution! ──
    let _ = engine
        .start_follow_session_v1(1, 1, 1, 3, false, true, true)
        .expect("start follow with check_mistakes=true");
    assert!(engine.is_check_mistakes().expect("is_check_mistakes"));
    let _ = engine
        .feed_pcm_chunk_le_at(ambient_silence_le(400), 400)
        .expect("sil");
    let _ = engine
        .feed_pcm_chunk_le_at(speech_pcm_le(3_600), 4_000)
        .expect("speech");

    let mut both_toks = Vec::new();
    both_toks.extend_from_slice(ref_idx.primary_form(0));
    both_toks.extend_from_slice(ref_idx.primary_form(1));
    both_toks.extend_from_slice(extra);
    let w2 = ref_idx.primary_form(2);
    both_toks.extend_from_slice(&w2[..2.min(w2.len())]);
    both_toks.extend_from_slice(&wrong_tok[..3.min(wrong_tok.len())]);
    for g in 3..8u32 {
        both_toks.extend_from_slice(ref_idx.primary_form(g));
    }
    let (both_le, _) = tilawa_logits_for(&both_toks);
    let mut reqs = Vec::new();
    for chunk in both_le.chunks(VOCAB_SIZE * 8 * 4) {
        let f = (chunk.len() / (VOCAB_SIZE * 4)) as u32;
        reqs.extend(
            engine
                .feed_ctc_logits_le(chunk.to_vec(), f, VOCAB_SIZE as u32)
                .expect("feed")
                .judge_requests,
        );
    }
    reqs.extend(engine.finish_session_le().expect("finish").judge_requests);
    let word_req = reqs
        .iter()
        .find(|r| r.word_index == 2 && !r.is_added)
        .cloned()
        .expect("word_req");
    let added_req = reqs
        .iter()
        .find(|r| r.word_index == 2 && r.is_added)
        .cloned()
        .expect("added_req");
    assert!(word_req.check_id > 0 && added_req.check_id > 0);
    assert_ne!(word_req.check_id, added_req.check_id);

    // Fail open ONLY the Added check -> Word stays pending!
    let fo_added = engine
        .judge_fail_open_for_check_le(2, added_req.check_id, true)
        .expect("fail open added");
    assert_eq!(fo_added.summary.wrong, 0);
    assert_eq!(engine.judge_stats().expect("stats").pending_count, 1);
    assert_eq!(engine.active_marks().expect("marks").len(), 1);
    assert_eq!(
        engine.active_marks().expect("marks")[0].kind,
        FfiHifzWordMarkKind::Added
    );

    // Submit Pass-1 for Word (`check_id = word_req.check_id, is_added = false`) -> Pass 2 -> Pass 2 cancels!
    let (a0, a1) = ref_idx.ayah_word_range(1, 1).expect("1:1 range");
    let mut p1_tokens = Vec::new();
    for g in a0..a1 {
        if g > a0 {
            p1_tokens.push(JUDGE_WORD);
        }
        let letters = ref_idx.letters(g);
        if g == 2 && letters.len() >= 4 {
            let mut perturbed = letters.to_vec();
            perturbed[2] = if perturbed[2] == 2 { 3 } else { 2 };
            p1_tokens.extend(perturbed);
        } else {
            p1_tokens.extend_from_slice(letters);
        }
    }
    let (p1_le, p1_frames) = judge_logits_for_tokens(&p1_tokens);
    let step1 = engine
        .submit_judge_logits_step_for_check_le(
            2,
            word_req.check_id,
            false,
            p1_le.clone(),
            p1_frames,
            4_200,
        )
        .expect("pass1 word");
    let p2_req = step1.padded_request.expect("pass2 req");
    assert_eq!(p2_req.check_id, word_req.check_id);
    assert!(!p2_req.is_added);

    let mut p2_tokens = vec![JUDGE_WORD];
    p2_tokens.extend_from_slice(ref_idx.letters(2));
    p2_tokens.push(JUDGE_WORD);
    let (p2_le, p2_frames) = judge_logits_for_tokens(&p2_tokens);
    let diff2 = engine
        .submit_padded_judge_logits_for_check_le(2, p2_req.check_id, p2_le.clone(), p2_frames)
        .expect("pass2 word");
    assert_eq!(diff2.summary.wrong, 0);
    assert_eq!(engine.judge_stats().expect("stats").pending_count, 0);

    // Stale Pass-1 & Pass-2 submissions for already-settled `word_req.check_id` MUST be no-ops!
    let stats_final = engine.judge_stats().expect("stats");
    let stale1 = engine
        .submit_judge_logits_step_for_check_le(2, word_req.check_id, false, p1_le, p1_frames, 4_300)
        .expect("stale pass1");
    assert!(stale1.padded_request.is_none());
    let stale2 = engine
        .submit_padded_judge_logits_for_check_le(2, p2_req.check_id, p2_le, p2_frames)
        .expect("stale pass2");
    assert!(stale2.word_updates.is_empty());
    assert_eq!(engine.judge_stats().expect("stats"), stats_final);
}

#[test]
fn ffi_r4_major1_peek_next_word_and_ayah_frontier_advancement() {
    let engine = FfiHifzEngine::new_from_ref_bytes(REF_MINI.to_vec()).expect("engine");

    // 1. Consecutive multi-tap `peek_next_word` across words and ayah boundary (`1:1` -> `1:2`).
    let snap = engine
        .start_follow_session_v1(1, 1, 1, 3, true, false, false)
        .expect("start follow 1:1..=1:3");
    assert_eq!(snap.len(), 10);
    assert_eq!(engine.revealed_through().expect("rt"), None);

    for pos in 1..=4u16 {
        let diff = engine.peek_next_word().expect("peek word");
        assert_eq!(diff.len(), 1);
        assert_eq!(
            (diff[0].surah, diff[0].ayah, diff[0].word_in_ayah),
            (1, 1, pos - 1)
        );
        assert!(diff[0].peeked);
        assert_eq!(diff[0].visibility, FfiHifzWordVisibility::Visible);
        let rt = engine.revealed_through().expect("rt").expect("some");
        assert_eq!((rt.surah, rt.ayah, rt.position), (1, 1, pos));
        assert!(engine.is_word_revealed(1, 1, pos).expect("rev"));
        if pos < 4 {
            assert!(!engine.is_word_revealed(1, 1, pos + 1).expect("not rev"));
        }
    }

    // 5th tap crosses `1:1` -> `1:2` word 1!
    let w_1_2 = engine.peek_next_word().expect("peek 1:2:1");
    assert_eq!(w_1_2.len(), 1);
    assert_eq!(
        (w_1_2[0].surah, w_1_2[0].ayah, w_1_2[0].word_in_ayah),
        (1, 2, 0)
    );
    let rt = engine.revealed_through().expect("rt").expect("some");
    assert_eq!((rt.surah, rt.ayah, rt.position), (1, 2, 1));
    assert!(engine.is_word_revealed(1, 2, 1).expect("1:2:1 revealed"));
    assert!(!engine.is_word_revealed(1, 2, 2).expect("1:2:2 hidden"));

    // 2. Consecutive `peek_next_ayah` (`1:1` -> `1:2`) followed by `peek_next_word` -> `1:3` word 1.
    let _ = engine
        .start_follow_session_v1(1, 1, 1, 3, true, false, false)
        .expect("restart 1:1..=1:3");
    let a1 = engine.peek_next_ayah().expect("peek ayah 1");
    assert_eq!(a1.len(), 4);
    assert!(a1.iter().all(|w| w.surah == 1 && w.ayah == 1 && w.peeked));
    let rt1 = engine.revealed_through().expect("rt1").expect("some");
    assert_eq!((rt1.surah, rt1.ayah, rt1.position), (1, 1, u16::MAX));

    let a2 = engine.peek_next_ayah().expect("peek ayah 2");
    assert_eq!(a2.len(), 4);
    assert!(a2.iter().all(|w| w.surah == 1 && w.ayah == 2 && w.peeked));
    let rt2 = engine.revealed_through().expect("rt2").expect("some");
    assert_eq!((rt2.surah, rt2.ayah, rt2.position), (1, 2, u16::MAX));

    let w_1_3 = engine.peek_next_word().expect("peek word after ayah");
    assert_eq!(w_1_3.len(), 1);
    assert_eq!(
        (w_1_3[0].surah, w_1_3[0].ayah, w_1_3[0].word_in_ayah),
        (1, 3, 0)
    );
    let rt3 = engine.revealed_through().expect("rt3").expect("some");
    assert_eq!((rt3.surah, rt3.ayah, rt3.position), (1, 3, 1));
    assert_eq!(engine.summary().expect("sum").peeks, 3);

    // 3. Cross-surah boundary `1:7` -> `2:1` -> `2:2` via consecutive `peek_next_word`.
    let _ = engine
        .start_follow_session_v1(1, 7, 2, 2, true, false, false)
        .expect("start 1:7..=2:2");
    for _ in 0..9 {
        assert_eq!(engine.peek_next_word().expect("1:7 word").len(), 1);
    }
    let cross_2_1 = engine.peek_next_word().expect("cross 1:7 -> 2:1");
    assert_eq!(cross_2_1.len(), 1);
    assert_eq!(
        (
            cross_2_1[0].surah,
            cross_2_1[0].ayah,
            cross_2_1[0].word_in_ayah
        ),
        (2, 1, 0)
    );
    let rt_2_1 = engine.revealed_through().expect("rt").expect("some");
    assert_eq!((rt_2_1.surah, rt_2_1.ayah, rt_2_1.position), (2, 1, 1));

    let cross_2_2 = engine.peek_next_word().expect("cross 2:1 -> 2:2");
    assert_eq!(cross_2_2.len(), 1);
    assert_eq!(
        (
            cross_2_2[0].surah,
            cross_2_2[0].ayah,
            cross_2_2[0].word_in_ayah
        ),
        (2, 2, 0)
    );
    let rt_2_2 = engine.revealed_through().expect("rt").expect("some");
    assert_eq!((rt_2_2.surah, rt_2_2.ayah, rt_2_2.position), (2, 2, 1));

    // 4. End-of-Quran clamping at `114:6`.
    let _ = engine
        .start_follow_session_v1(114, 5, 114, 6, true, false, false)
        .expect("start 114:5..=114:6");
    assert_eq!(engine.peek_next_ayah().expect("114:5").len(), 5);
    assert_eq!(engine.peek_next_ayah().expect("114:6").len(), 3);
    let rt_end = engine.revealed_through().expect("rt end").expect("some");
    assert_eq!(
        (rt_end.surah, rt_end.ayah, rt_end.position),
        (114, 6, u16::MAX)
    );
    assert_eq!(engine.summary().expect("sum").peeks, 2);

    assert!(engine.peek_next_word().expect("clamp word").is_empty());
    assert!(engine.peek_next_ayah().expect("clamp ayah").is_empty());
    assert_eq!(
        engine.revealed_through().expect("rt").expect("some"),
        rt_end
    );
    assert_eq!(engine.summary().expect("sum").peeks, 2);
}
