//! End-of-take tail recovery and "Which Ayah?" identification and following.

use std::sync::Arc;

use super::*;
use bayaan_hifz::aligner::WordStatus;
use bayaan_hifz::constants::{AlternativesTable, FollowerConstants, V1Constants};
use bayaan_hifz::engine::{HifzPipeline, PipelineConfig, TILAWA_WINDOW_FRAMES};
use bayaan_hifz::fbank::{HOP, NUM_BINS, SAMPLE_RATE};
use bayaan_hifz::identify::{
    AyahIdentifyEngine, IDENTIFY_TIMEOUT_MS, IdentifyConfig, IdentifyIndex, IdentifyStatus,
    TilawaEngineVersion,
};
use bayaan_hifz::reference::ReferenceIndex;
use bayaan_hifz::session::HifzMode;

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

    let ids_of =
        |s: &str| -> Vec<u8> { s.chars().filter_map(bayaan_hifz::tokens::id_of).collect() };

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
