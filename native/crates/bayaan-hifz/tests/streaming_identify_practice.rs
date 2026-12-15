//! Integration tests for Milestone 3 streaming engines & UX state machines:
//! - `drain_tail_windows` recovering trailing ~320–450 ms speech without truncation
//! - Whole-Quran `AyahIdentifyEngine` ("Which Ayah?") PCM -> fbank -> CTC -> `verse_candidate` + `word_progress` + `twins`
//! - `PracticeEngine` (`Correction` retry loops, `structural: correction` flags, `Tracking` mode, `judge_practice`)
//! - Passage reveal (`recitationHideText` boolean, `RevealedThrough`, `peek_word`, `peek_ayah`),
//!   cross-surah ranges, `mark_at_char` (`recitationTap.test.ts` parity), and interruption lifecycle.

#![deny(clippy::unwrap_used)]

use std::collections::HashSet;
use std::sync::Arc;

use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, PipelineConfig, TILAWA_WINDOW_FRAMES};
use bayaan_hifz::fbank::{HOP, NUM_BINS, SAMPLE_RATE};
use bayaan_hifz::identify::{
    AyahIdentifyEngine, IDENTIFY_TIMEOUT_MS, IdentifyConfig, IdentifyIndex, IdentifyStatus,
    TilawaEngineVersion,
};
use bayaan_hifz::marks::{
    INTERRUPTION_GIVE_UP_MS, LineWordCharSpan, MIC_SILENT_MS, RecitationLifecycleState,
    RecitationStopReason, RecitationWordMark, RevealedThrough, SessionLifecycleTracker, WHOLE_AYAH,
    WordMarkKind, WordMarkStatus, advance_revealed, is_revealed, mark_at_char, peek_ayah,
    peek_word,
};
use bayaan_hifz::practice::{
    PracticeCorrectionFlag, PracticeCorrectionKind, PracticeCorrectionSource, PracticeEngine,
    PracticeMode, PracticeOutcome, PracticeTarget, judge_practice,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::{HifzMode, WordVisibility};
use bayaan_hifz::tokens::{BLANK, VOCAB_SIZE};

const REF_MINI: &[u8] = include_bytes!("fixtures/ref-mini.json");

fn load_mini_ref() -> Arc<ReferenceIndex> {
    Arc::new(ReferenceIndex::from_json_bytes(REF_MINI).expect("load ref-mini.json"))
}

/// Builds clean peaked Tilawa 38-class CTC logits emitting `tokens` with 2 active frames +
/// 1 blank separator per token and optional leading/trailing blank frames.
fn synthetic_tilawa_logits(
    tokens: &[u8],
    leading_blanks: usize,
    trailing_blanks: usize,
) -> Vec<f32> {
    let mut seq = Vec::with_capacity(leading_blanks + tokens.len() * 3 + trailing_blanks);
    seq.extend(std::iter::repeat_n(BLANK, leading_blanks));
    for &t in tokens {
        seq.push(t);
        seq.push(t);
        seq.push(BLANK);
    }
    seq.extend(std::iter::repeat_n(BLANK, trailing_blanks));

    let mut out = vec![-12.0f32; seq.len() * VOCAB_SIZE];
    for (frame, &tok) in seq.iter().enumerate() {
        out[frame * VOCAB_SIZE + usize::from(tok)] = -0.02;
    }
    out
}

/// Collects the primary Tilawa phoneme sequence for a list of `(surah, ayah)` ayahs.
fn ayah_phonemes(reference: &ReferenceIndex, ayahs: &[(u16, u16)]) -> Vec<u8> {
    let mut toks = Vec::new();
    for &(surah, ayah) in ayahs {
        let idx = reference.ayah_index(surah, ayah).expect("ayah exists");
        let (_, _, first_word, wc) = reference.ayah_meta(idx).expect("ayah meta");
        for off in 0..u32::from(wc) {
            toks.extend_from_slice(reference.primary_form(first_word + off));
        }
    }
    toks
}

/// Generates a speech-like 16 kHz PCM buffer of `duration_ms` ms.
fn speech_pcm(duration_ms: usize) -> Vec<i16> {
    let samples = (SAMPLE_RATE * duration_ms) / 1_000;
    (0..samples)
        .map(|i| {
            let t = i as f32 / SAMPLE_RATE as f32;
            let wave = 0.25 * (2.0 * std::f32::consts::PI * 240.0 * t).sin()
                + 0.10 * (2.0 * std::f32::consts::PI * 720.0 * t).sin();
            (wave * 32_767.0) as i16
        })
        .collect()
}

/// Calibrates the VAD noise floor with 400 ms of ambient room silence before speech begins.
fn ambient_silence_pcm() -> Vec<i16> {
    vec![0i16; (SAMPLE_RATE * 400) / 1_000]
}

// ── 1. `drain_tail_windows` End-of-Take Tail Speech Recovery ────────────────

#[test]
fn drain_tail_windows_recovers_final_320_to_450ms_and_is_idempotent() {
    let reference = load_mini_ref();
    let mut pipe = HifzPipeline::new_follow_v1(
        Arc::clone(&reference),
        (1, 1),
        (1, 2),
        false,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    )
    .expect("start pipeline");

    // Calibrate VAD floor with ambient silence, then push 800 ms of speech -> >= 1 full window.
    let quiet = pipe.push_pcm(&ambient_silence_pcm());
    assert_eq!(quiet.window_count, 0);

    let pcm_800ms = speech_pcm(800);
    let step = pipe.push_pcm(&pcm_800ms);
    assert!(
        step.window_count >= 1,
        "800ms speech after ambient silence should emit >= 1 streaming window, got {}",
        step.window_count
    );

    // Push another 360 ms of tail speech (less than a full 45-frame window past last emission).
    let pcm_tail = speech_pcm(360);
    let _ = pipe.push_pcm(&pcm_tail);

    let (tail_fbanks, tail_count) = pipe.drain_tail_windows();
    assert!(
        tail_count >= 1,
        "drain_tail_windows must emit trailing padded window(s) for ~360ms tail speech"
    );
    assert_eq!(
        tail_fbanks.len(),
        tail_count as usize * TILAWA_WINDOW_FRAMES * NUM_BINS
    );
    // Calling drain_tail_windows a second time must be idempotent (0 duplicate windows).
    let (second_fbanks, second_count) = pipe.drain_tail_windows();
    assert_eq!(second_count, 0);
    assert!(second_fbanks.is_empty());

    // Now feed phonemes where the last word of 1:1 arrives ONLY in the drained tail window.
    let (first_w, end_w) = reference.passage_range((1, 1), (1, 1)).expect("1:1 range");
    assert_eq!(end_w - first_w, 4);
    let mut prefix_toks = Vec::new();
    for w in first_w..end_w - 1 {
        prefix_toks.extend_from_slice(reference.primary_form(w));
    }
    let last_word_toks = reference.primary_form(end_w - 1).to_vec();

    let _ = pipe.push_ctc_logits(&synthetic_tilawa_logits(&prefix_toks, 2, 1));
    let before_tail = pipe.snapshot();
    assert_ne!(
        before_tail[3].status,
        WordStatus::Revealed,
        "last word must not yet be matched before tail logits arrive"
    );

    // Tail window CTC logits deliver the final word of 1:1.
    let _ = pipe.push_ctc_logits(&synthetic_tilawa_logits(&last_word_toks, 1, 2));
    let done = pipe.finish();
    assert!(
        done.summary.correct >= 4,
        "draining tail window must recover the final word of 1:1, got correct={}",
        done.summary.correct
    );

    // Also verify short utterances (<450ms total after ambient silence, 0 streaming windows)
    // still drain 1 padded tail window so end-of-session speech is never dropped!
    let mut short_pipe = HifzPipeline::new(
        reference,
        (1, 1),
        (1, 1),
        PipelineConfig {
            mode: HifzMode::HideAll,
            check_mistakes: true,
            enable_second_look: false,
            hint_after_ms: 0,
        },
    )
    .expect("short pipe");
    let _ = short_pipe.push_pcm(&ambient_silence_pcm());
    let short_pcm = speech_pcm(200); // 200 ms speech + 200 ms pre-roll = 400 ms < 450 ms window
    assert!(short_pcm.len() < TILAWA_WINDOW_FRAMES * HOP);
    let short_step = short_pipe.push_pcm(&short_pcm);
    assert_eq!(short_step.window_count, 0);
    let (short_tail, short_tail_count) = short_pipe.drain_tail_windows();
    assert_eq!(short_tail_count, 1);
    assert_eq!(short_tail.len(), TILAWA_WINDOW_FRAMES * NUM_BINS);
}

// ── 2. Whole-Quran `AyahIdentifyEngine` ("Which Ayah?") ─────────────────────

#[test]
fn ayah_identify_streams_pcm_tail_and_ctc_without_passage_pipeline() {
    let reference = load_mini_ref();
    let index = Arc::new(IdentifyIndex::build(&reference));

    // Test identifying 112:1 (Al-Ikhlas) with zero passage setup and V1 default.
    let mut engine = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        Arc::clone(&index),
        IdentifyConfig::default(),
    );

    let _ = engine.push_pcm(&ambient_silence_pcm());
    let pcm_step = engine.push_pcm(&speech_pcm(800));
    assert!(pcm_step.window_count >= 1);
    let (_, tail_count) = engine.drain_tail_windows();
    assert!(tail_count <= 2);

    let toks_112_1 = ayah_phonemes(&reference, &[(112, 1)]);
    let logits = synthetic_tilawa_logits(&toks_112_1, 2, 2);
    let update = engine.push_ctc_logits(&logits);

    assert_eq!(update.status, IdentifyStatus::Found);
    assert_eq!(update.matched, Some((112, 1)));
    assert_eq!(update.current, Some((112, 1)));
    assert!(
        !update.verse_candidates.is_empty(),
        "must emit ranked verse_candidates"
    );
    assert_eq!(
        (
            update.verse_candidates[0].surah,
            update.verse_candidates[0].ayah
        ),
        (112, 1)
    );
    let wp = update
        .word_progress
        .expect("must emit word_progress once ayah is locked");
    assert_eq!((wp.surah, wp.ayah), (112, 1));
    assert!(wp.total_words >= 4);
    assert!(!wp.matched_indices.is_empty());

    // Continue into 112:2 -> `current` advances while `matched` stays on the first locked ayah.
    let toks_112_2 = ayah_phonemes(&reference, &[(112, 2)]);
    let follow_upd = engine.push_ctc_logits(&synthetic_tilawa_logits(&toks_112_2, 1, 2));
    assert_eq!(follow_upd.matched, Some((112, 1)));
    assert!(
        follow_upd.current == Some((112, 2)) || follow_upd.current == Some((112, 1)),
        "current should track 112:1 or advance to 112:2, got {:?}",
        follow_upd.current
    );

    let summary = engine.finish();
    assert_eq!(summary.status, IdentifyStatus::Found);
    assert_eq!(summary.matched, Some((112, 1)));
    assert_eq!(summary.engine_version, TilawaEngineVersion::V1);
    assert!(!summary.recited_ayat.is_empty());
}

#[test]
fn ayah_identify_respects_timeout_and_v0_compat_tag() {
    let reference = load_mini_ref();
    let index = Arc::new(IdentifyIndex::build(&reference));

    let mut engine = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        Arc::clone(&index),
        IdentifyConfig {
            hint: Some((1, 2)),
            timeout_ms: IDENTIFY_TIMEOUT_MS,
            engine_version: TilawaEngineVersion::V0,
        },
    );

    // Feed 20.5 seconds of digital silence -> should time out as NotFound.
    let silence_1s = vec![0i16; SAMPLE_RATE];
    for _ in 0..21 {
        let _ = engine.push_pcm(&silence_1s);
    }
    assert_eq!(engine.status(), IdentifyStatus::NotFound);

    let summary = engine.finish();
    assert_eq!(summary.status, IdentifyStatus::NotFound);
    assert_eq!(summary.matched, None);
    assert_eq!(summary.engine_version, TilawaEngineVersion::V0);
}

#[test]
fn ayah_identify_full_quran_ref_v3_and_identical_ayat_twins_when_available() {
    let ref_v3_path = std::env::var("BAYAAN_TILAWA_REF_V3_PATH")
        .ok()
        .filter(|v| !v.is_empty())
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| p.join("node_modules/@tilawa/core-v1/assets/ref-v3.json"))
        });
    let Some(ref_v3_path) = ref_v3_path.filter(|p| p.is_file()) else {
        // CI / sandbox environments without ref-v3.json skip gracefully; mini-ref tests still run.
        return;
    };
    let bytes = std::fs::read(&ref_v3_path).expect("read full ref-v3.json");
    let reference = Arc::new(ReferenceIndex::from_json_bytes(&bytes).expect("parse full ref-v3"));
    assert_eq!(reference.ayah_count(), 6_236);

    // Verify `identical_ayat_of` on Ar-Rahman 55:13 (31 identical occurrences -> 30 twins).
    let twins_55_13 = reference.identical_ayat_of(55, 13);
    assert_eq!(
        twins_55_13.len(),
        30,
        "Ar-Rahman 55:13 must have 30 identical twins"
    );
    assert!(twins_55_13.contains(&(55, 16)));
    assert!(!twins_55_13.contains(&(55, 13)));

    // Verify whole-Quran identification across all 6,236 ayahs on Ayat al-Kursi (2:255) & 55:13!
    let index = Arc::new(IdentifyIndex::build(&reference));
    let mut engine = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        Arc::clone(&index),
        IdentifyConfig::default(),
    );
    let kursi_toks = ayah_phonemes(&reference, &[(2, 255)]);
    // First ~120 phonemes (opening phrase of Ayat al-Kursi)
    let opening = &kursi_toks[..kursi_toks.len().min(60)];
    let upd = engine.push_ctc_logits(&synthetic_tilawa_logits(opening, 2, 2));
    assert_eq!(upd.status, IdentifyStatus::Found);
    assert_eq!(upd.matched, Some((2, 255)));

    // Reciting 55:13 with hint=(55, 16) surfaces twins!
    let mut twin_engine = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        index,
        IdentifyConfig {
            hint: Some((55, 16)),
            ..IdentifyConfig::default()
        },
    );
    let rahman_toks = ayah_phonemes(&reference, &[(55, 13)]);
    let twin_upd = twin_engine.push_ctc_logits(&synthetic_tilawa_logits(&rahman_toks, 2, 2));
    assert_eq!(twin_upd.status, IdentifyStatus::Found);
    assert_eq!(twin_upd.twins.len(), 30);
}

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

    // Also verify `similarAyah` structural flag when reciting an ayah outside the expected passage.
    let mut sim_engine = PracticeEngine::new(
        Arc::clone(&reference),
        index,
        PracticeTarget {
            from: Some((1, 2)),
            to: Some((1, 2)),
            mode: PracticeMode::Correction,
            ..PracticeTarget::default()
        },
    )
    .expect("start similar-verse practice");
    let outside_toks = ayah_phonemes(&reference, &[(112, 1)]);
    let _ = sim_engine.push_ctc_logits(&synthetic_tilawa_logits(&outside_toks, 2, 2));
    let sim_summary = sim_engine.finish();
    assert_eq!(sim_summary.outcome, PracticeOutcome::Flagged);
    assert!(
        sim_summary
            .flags
            .iter()
            .any(|f| f.shown_kind == "similarAyah" && f.surah == 1 && f.ayah == 2),
        "reciting 112:1 when practicing 1:2 must emit structural similarAyah flag, got {:?}",
        sim_summary.flags
    );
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

#[test]
fn identify_and_free_follow_cross_surah_basmala_and_relocation_regression() {
    let json = r#"{
      "version": "ref-v3",
      "inventory": {"id": "tilawa-atomic-v3", "size": 38, "compact_tokens": "|ءبتثجحخدذرزسشصضطظعغفقكلمنهويںaiuAIU~"},
      "ayahs": [
        {"s": 1, "a": 1, "w": ["بِسْمِ","ٱللَّهِ","ٱلرَّحْمَـٰنِ","ٱلرَّحِيمِ"], "p": "بiسمi|لAهi|رaحمAنi|رaحIم", "o": [0, 6, 11, 19]},
        {"s": 1, "a": 2, "w": ["ٱلْحَمْدُ","لِلَّهِ","رَبِّ","ٱلْعَـٰلَمِينَ"], "p": "ءaلحaمدu|لiلAهi|رaبi|عAلaمIن", "o": [0, 8, 14, 19]},
        {"s": 1, "a": 7, "w": ["صِرَٰطَ","ٱلَّذِينَ","أَنْعَمْتَ","عَلَيْهِمْ"], "p": "صiرAطa|لaذIنa|ءaنعaمتa|عaلaيهiم", "o": [0, 6, 13, 21]},
        {"s": 2, "a": 1, "w": ["الٓمٓ"], "p": "ءaلiف|لAم|مIم", "o": [0]},
        {"s": 55, "a": 13, "w": ["فَبِأَىِّ","ءَالَاءِ","رَبِّكُمَا","تُكَذِّبَانِ"], "p": "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن", "o": [0, 8, 15, 24]},
        {"s": 55, "a": 16, "w": ["فَبِأَىِّ","ءَالَاءِ","رَبِّكُمَا","تُكَذِّبَانِ"], "p": "فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن", "o": [0, 8, 15, 24]}
      ]
    }"#;
    let reference = Arc::new(ReferenceIndex::from_json_bytes(json.as_bytes()).expect("ref"));
    let index = Arc::new(IdentifyIndex::build(&reference));

    let ids_of = |s: &str| -> Vec<u8> {
        s.chars()
            .filter_map(bayaan_hifz::tokens::id_of)
            .collect()
    };

    // Scenario 1A: Identify with bare Basmala surfaces 1:1 in `verse_candidates` without
    // prematurely locking before another Surah follows, then locks onto 1:1 on `finish()`.
    let mut id_eng = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        Arc::clone(&index),
        IdentifyConfig::default(),
    );
    let basmala_logits = synthetic_tilawa_logits(&ids_of("بiسمi|لAهi|رaحمAنi|رaحIم"), 2, 2);
    let id_upd = id_eng.push_ctc_logits(&basmala_logits);
    assert_eq!(id_upd.status, IdentifyStatus::Listening);
    assert_eq!(id_upd.matched, None);
    assert!(!id_upd.verse_candidates.is_empty());
    assert_eq!(id_upd.verse_candidates[0].surah, 1);
    assert_eq!(id_upd.verse_candidates[0].ayah, 1);
    let id_sum = id_eng.finish();
    assert_eq!(id_sum.matched, Some((1, 1)));

    // Identify with Basmala followed by Surah 55:13 must NOT false-lock Al-Fatihah; locks 55:13.
    let mut id_other = AyahIdentifyEngine::new(
        Arc::clone(&reference),
        Arc::clone(&index),
        IdentifyConfig::default(),
    );
    let _ = id_other.push_ctc_logits(&basmala_logits);
    let rahman_logits =
        synthetic_tilawa_logits(&ids_of("فaبiءaيi|ءAلAءi|رaبiكuمA|تuكaذiبAن"), 2, 2);
    let id_other_upd = id_other.push_ctc_logits(&rahman_logits);
    assert_eq!(id_other_upd.matched, Some((55, 13)));

    // Scenario 1B: Free recitation on Page 531 reciting Al-Fatihah 1:1 + 1:2 locks cleanly onto 1:1.
    let mut pipe1b = HifzPipeline::new_free_follow_v1(
        Arc::clone(&reference),
        Arc::clone(&index),
        Some((55, 13)),
        vec![(55, 13), (55, 16)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let fatihah_logits = synthetic_tilawa_logits(
        &ids_of("بiسمi|لAهi|رaحمAنi|رaحIم|ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"),
        2,
        2,
    );
    let diff1b = pipe1b.push_ctc_logits_at(&fatihah_logits, 1_500);
    assert!(pipe1b.is_locked());
    assert!(diff1b.new_mistakes.is_empty());
    assert!(pipe1b.active_marks().is_empty());
    let snap1b = pipe1b.snapshot();
    assert_eq!(snap1b[0].surah, 1);
    assert_eq!(snap1b[0].ayah, 1);

    // Scenario 1C: Bare Basmala + 2s silence stays unlocked -> 55:13 locks -> mid-take Basmala
    // drops lock cleanly -> 1:2 re-locks onto 1:1 with zero false mistakes!
    let mut pipe1c = HifzPipeline::new_free_follow_v1(
        Arc::clone(&reference),
        Arc::clone(&index),
        Some((55, 13)),
        vec![(55, 13), (55, 16)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let bas_diff = pipe1c.push_ctc_logits_at(&basmala_logits, 1_000);
    assert!(!pipe1c.is_locked());
    assert!(bas_diff.new_mistakes.is_empty());
    let pause_step = pipe1c.push_pcm_at(&vec![0i16; SAMPLE_RATE * 2], 3_000);
    assert!(!pipe1c.is_locked());
    assert!(pause_step.word_updates.is_empty());

    let rah_diff = pipe1c.push_ctc_logits_at(&rahman_logits, 4_500);
    assert!(pipe1c.is_locked());
    assert_eq!(pipe1c.snapshot()[0].surah, 55);
    assert!(rah_diff.new_mistakes.is_empty());
    assert!(pipe1c.active_marks().is_empty());

    let mid_bas_diff = pipe1c.push_ctc_logits_at(&basmala_logits, 6_000);
    assert!(!pipe1c.is_locked());
    assert!(mid_bas_diff.new_mistakes.is_empty());

    let f2_logits = synthetic_tilawa_logits(&ids_of("ءaلحaمدu|لiلAهi|رaبi|عAلaمIن"), 2, 2);
    let f2_diff = pipe1c.push_ctc_logits_at(&f2_logits, 7_500);
    assert!(pipe1c.is_locked());
    assert_eq!(pipe1c.snapshot()[0].surah, 1);
    assert_eq!(pipe1c.snapshot()[0].ayah, 1);
    assert!(f2_diff.new_mistakes.is_empty());
    assert!(pipe1c.active_marks().is_empty());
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
