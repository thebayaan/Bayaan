//! Free recitation acquire, lock and relocation tests.

use super::*;

#[test]
fn free_follow_acquires_fatihah_from_other_page_without_false_mistakes() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
    // Simulates opening Mushaf on a non-Fatihah page that starts another Surah (`114:1..=114:3`)
    // and reciting Al-Fatihah (`1:1` + `1:2`) instead — must emit ZERO mistakes on `114:1` and
    // seamlessly lock onto `(1, 1)`!
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((114, 1)),
        vec![(114, 1), (114, 2), (114, 3)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    assert!(!pipe.is_locked());
    assert_eq!(pipe.current_verse_location(), None);
    assert!(pipe.active_marks().is_empty());

    let (s1, e2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
    let phonemes: Vec<u8> = (s1..e2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    let logits = ctc_logits_for(&phonemes);
    for chunk in logits.chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "must NEVER emit false mistakes on open page while acquiring or locking: {:?}",
            diff.new_mistakes
        );
    }
    assert!(pipe.is_locked(), "must lock onto Al-Fatihah 1:1");
    assert_eq!(pipe.locked_ayah(), Some((1, 1)));
    assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(1));
    let fin = pipe.finish();
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
    assert!(pipe.active_marks().is_empty());
    assert_eq!(pipe.snapshot()[0].surah, 1);
    assert_eq!(pipe.snapshot()[0].ayah, 1);
    assert_eq!(pipe.snapshot()[0].status, WordStatus::Revealed);
}

#[test]
fn free_follow_basmala_plus_breath_pause_never_false_locks_fatihah() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let basmala_ph: Vec<u8> = (b0..b1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();

    // Case A: Opened on a mid-Surah page (NO surah start on page: `2:3..2:5`), reader says
    // Basmala (`1:1`), pauses 1.5s for breath, and then starts `112:1` (Al-Ikhlas).
    // MUST NOT false-lock onto Al-Fatihah `(1, 1)` during or after the breath pause, and MUST
    // lock cleanly onto `(112, 1)` with ZERO mistakes once `112:1` is spoken!
    let mut pipe_other = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((2, 3)),
        vec![(2, 3), (2, 4), (2, 5)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let _ = pipe_other.push_pcm(&voiced_pcm(1.0));
    for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_other.push_ctc_logits(chunk);
    }
    assert!(
        !pipe_other.is_locked(),
        "bare Basmala alone must NEVER prematurely lock Al-Fatihah"
    );
    let pause_step = pipe_other.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.6) as usize]);
    assert!(
        !pipe_other.is_locked(),
        "breath pause after Basmala must NEVER false-lock Al-Fatihah"
    );
    assert!(pause_step.word_updates.is_empty());
    assert!(pipe_other.active_marks().is_empty());

    let (i0, i1) = ref_idx.ayah_word_range(112, 1).expect("112:1");
    let ikhlas_ph: Vec<u8> = (i0..i1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe_other.push_ctc_logits(chunk);
        assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
    }
    assert!(
        pipe_other.is_locked(),
        "must lock onto 112:1 after Basmala + pause"
    );
    assert_eq!(pipe_other.locked_ayah(), Some((112, 1)));
    let fin_other = pipe_other.finish();
    assert_eq!(fin_other.summary.wrong, 0);
    assert_eq!(fin_other.summary.skipped, 0);

    // Case B: Opened on page with Surah start `114:1`, reader says Basmala (`1:1`) and
    // immediately continues into `114:1` -> locks onto `(114, 1)` (NOT Page 1!) with 0 mistakes!
    let mut pipe_surah = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((114, 1)),
        vec![(114, 1), (114, 2)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (n0, n1) = ref_idx.ayah_word_range(114, 1).expect("114:1");
    let mut combined = basmala_ph.clone();
    for g in n0..n1 {
        combined.extend_from_slice(ref_idx.primary_form(g));
    }
    for chunk in ctc_logits_for(&combined).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_surah.push_ctc_logits(chunk);
    }
    assert!(pipe_surah.is_locked());
    assert_eq!(
        pipe_surah.locked_ayah(),
        Some((114, 1)),
        "Basmala followed immediately by open-page Surah opening must lock onto 114:1"
    );
    let fin = pipe_surah.finish();
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);

    // Case C: Opened on a non-Fatihah page, reader says Basmala + breath pause + Al-Fatihah
    // `1:2` -> locks onto `(1, 1)` with BOTH `1:1` and `1:2` revealed and 0 mistakes!
    let mut pipe_fatihah = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((2, 3)),
        vec![(2, 3), (2, 4)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let _ = pipe_fatihah.push_pcm(&voiced_pcm(1.0));
    for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_fatihah.push_ctc_logits(chunk);
    }
    let _ = pipe_fatihah.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.2) as usize]);
    assert!(!pipe_fatihah.is_locked());
    let (f20, f21) = ref_idx.ayah_word_range(1, 2).expect("1:2");
    let fatihah2_ph: Vec<u8> = (f20..f21)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&fatihah2_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_fatihah.push_ctc_logits(chunk);
    }
    assert!(pipe_fatihah.is_locked());
    assert_eq!(pipe_fatihah.locked_ayah(), Some((1, 1)));
    let fin_f = pipe_fatihah.finish();
    assert_eq!(fin_f.summary.wrong, 0);
    assert_eq!(fin_f.summary.skipped, 0);
    assert_eq!(pipe_fatihah.snapshot()[0].status, WordStatus::Revealed);
}

#[test]
fn free_follow_locked_on_fatihah_relocates_to_different_surah_with_zero_false_mistakes() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

    // 1. Lock genuinely onto Al-Fatihah (`1:1` + `1:2`), then jump forward across Surahs
    //    to `112:1` + `112:2` (even when `112:1` sits in the forward passage of `ref-mini`):
    //    MUST land on Surah 112 with ZERO false mistakes!
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((1, 1)),
        vec![(1, 1), (1, 2), (1, 3)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
    let fatihah_ph: Vec<u8> = (f0..f2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    assert!(pipe.is_locked());
    assert_eq!(pipe.locked_ayah(), Some((1, 1)));

    let (i0, i2) = ref_idx
        .passage_range((112, 1), (112, 2))
        .expect("112:1..112:2");
    let ikhlas_ph: Vec<u8> = (i0..i2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "jumping to another Surah must NEVER emit false mistakes on old Surah: {:?}",
            diff.new_mistakes
        );
    }
    assert!(pipe.is_locked());
    assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(112));
    let fin = pipe.finish();
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
    assert!(pipe.active_marks().is_empty());

    // 2. Lock onto Surah 114 (`114:1` + `114:2`, at the end of `ref-mini` so `112:1` is
    //    OUTSIDE the locked passage!), then recite `112:1` + `112:2` -> exercises whole-Quran
    //    `try_relocate_locked` directly with ZERO false mistakes!
    let mut pipe_reloc = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((114, 1)),
        vec![(114, 1), (114, 2)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (n0, n2) = ref_idx
        .passage_range((114, 1), (114, 2))
        .expect("114:1..114:2");
    let nas12_ph: Vec<u8> = (n0..n2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&nas12_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_reloc.push_ctc_logits(chunk);
    }
    assert_eq!(pipe_reloc.locked_ayah(), Some((114, 1)));
    for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe_reloc.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "out-of-passage relocation must NEVER emit false mistakes: {:?}",
            diff.new_mistakes
        );
    }
    assert!(pipe_reloc.is_locked());
    assert_eq!(
        pipe_reloc.locked_ayah(),
        Some((112, 1)),
        "must relocate out-of-passage from 114:1 onto 112:1"
    );
    assert_eq!(
        pipe_reloc.current_verse_location().map(|(s, _, _)| s),
        Some(112)
    );
    let fin_reloc = pipe_reloc.finish();
    assert_eq!(fin_reloc.summary.wrong, 0);
    assert_eq!(fin_reloc.summary.skipped, 0);
    assert!(pipe_reloc.active_marks().is_empty());

    // 3. Also verify mid-take Basmala while locked drops lock cleanly and locks next Surah!
    let mut pipe_b = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((1, 1)),
        vec![(1, 1), (1, 2)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_b.push_ctc_logits(chunk);
    }
    assert_eq!(pipe_b.locked_ayah(), Some((1, 1)));
    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let basmala_ph: Vec<u8> = (b0..b1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe_b.push_ctc_logits(chunk);
        assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
    }
    assert!(
        !pipe_b.is_locked(),
        "mid-take Basmala when local fit is poor must drop lock to re-acquire next Surah"
    );
    let (n0, n1) = ref_idx.ayah_word_range(114, 1).expect("114:1");
    let nas_ph: Vec<u8> = (n0..n1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&nas_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe_b.push_ctc_logits(chunk);
    }
    assert!(pipe_b.is_locked());
    assert_eq!(pipe_b.locked_ayah(), Some((114, 1)));
    assert_eq!(pipe_b.finish().summary.wrong, 0);
}

#[test]
fn free_follow_full_quran_ali_imran_basmala_saffat_user_scenario() {
    let ref_v3_path = std::env::var("BAYAAN_TILAWA_REF_V3_PATH")
        .ok()
        .filter(|v| !v.is_empty())
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| p.join("Bayaan/node_modules/@tilawa/core-v1/assets/ref-v3.json"))
        });
    let Some(ref_v3_path) = ref_v3_path.filter(|p| p.is_file()) else {
        return;
    };
    let bytes = std::fs::read(&ref_v3_path).expect("read full ref-v3.json");
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(&bytes).expect("parse ref-v3"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

    // Exact user scenario: open on mid-Ali Imran (Page 63: 3:101..3:108, NO surah start),
    // say Basmala (`1:1`), pause 1.5s for breath, then recite As-Saffat `37:1` + `37:2`!
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((3, 101)),
        (101..=108).map(|a| (3, a)).collect(),
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let _ = pipe.push_pcm(&voiced_pcm(1.0));
    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let basmala_ph: Vec<u8> = (b0..b1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        assert!(diff.new_mistakes.is_empty());
    }
    assert!(
        !pipe.is_locked(),
        "Basmala on Ali Imran page must NOT false-lock onto Al-Fatihah"
    );
    let _ = pipe.push_pcm(&vec![0i16; (SAMPLE_RATE as f32 * 1.5) as usize]);
    assert!(
        !pipe.is_locked(),
        "breath pause after Basmala on Ali Imran page must NOT false-lock onto Al-Fatihah"
    );

    let (s0, s2) = ref_idx.passage_range((37, 1), (37, 2)).expect("37:1..37:2");
    let saffat_ph: Vec<u8> = (s0..s2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&saffat_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "reciting As-Saffat after Basmala must have 0 mistakes: {:?}",
            diff.new_mistakes
        );
    }
    assert!(pipe.is_locked(), "must lock onto As-Saffat 37:1");
    assert_eq!(pipe.locked_ayah(), Some((37, 1)));
    assert_eq!(pipe.current_verse_location().map(|(s, _, _)| s), Some(37));
    let fin = pipe.finish();
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
    assert!(pipe.active_marks().is_empty());

    // Scenario 2: Already locked onto Al-Fatihah (`1:1` + `1:2`), user pauses then recites
    // As-Saffat `37:1` + `37:2` -> MUST relocate cleanly to `(37, 1)` with ZERO false mistakes!
    let mut pipe2 = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((3, 101)),
        (101..=108).map(|a| (3, a)).collect(),
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
    let fatihah_ph: Vec<u8> = (f0..f2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&fatihah_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe2.push_ctc_logits(chunk);
    }
    assert_eq!(pipe2.locked_ayah(), Some((1, 1)));
    for chunk in ctc_logits_for(&saffat_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe2.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "switching from Fatihah to As-Saffat must NOT mark Fatihah wrong: {:?}",
            diff.new_mistakes
        );
    }
    assert_eq!(pipe2.locked_ayah(), Some((37, 1)));
    assert_eq!(pipe2.current_verse_location().map(|(s, _, _)| s), Some(37));
    let fin2 = pipe2.finish();
    assert_eq!(fin2.summary.wrong, 0);
    assert_eq!(fin2.summary.skipped, 0);
    assert!(pipe2.active_marks().is_empty());

    // Scenario 3: Shared opening `الْحَمْدُ لِلَّهِ` (`1:2`, `6:1`, `18:1`, `34:1`, `35:1`)
    // waits for the disambiguating word and locks accurately onto `6:1` (Al-An'am)!
    let mut pipe3 = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((3, 101)),
        (101..=108).map(|a| (3, a)).collect(),
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (a6_0, a6_1) = ref_idx.ayah_word_range(6, 1).expect("6:1");
    let anam_opening: Vec<u8> = (a6_0..(a6_0 + 5).min(a6_1))
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    let mut with_basmala = basmala_ph;
    with_basmala.extend_from_slice(&anam_opening);
    for chunk in ctc_logits_for(&with_basmala).chunks(VOCAB_SIZE * 8) {
        let _ = pipe3.push_ctc_logits(chunk);
    }
    assert_eq!(
        pipe3.locked_ayah(),
        Some((6, 1)),
        "Basmala + Al-An'am 6:1 opening must disambiguate from Fatihah 1:2 and lock onto 6:1"
    );
}

#[test]
fn free_follow_mid_page_start_does_not_mark_preceding_ayah_skipped() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
    // Page has `112:1..=112:4`; user starts reciting at `112:3` -> locks onto `(112, 3)`
    // without marking `112:1` or `112:2` missed!
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        id_idx,
        Some((112, 1)),
        vec![(112, 1), (112, 2), (112, 3), (112, 4)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let (s, e) = ref_idx.passage_range((112, 3), (112, 4)).expect("112:3..4");
    let ph: Vec<u8> = (s..e)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let fin = pipe.finish();
    assert_eq!(pipe.locked_ayah(), Some((112, 3)));
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
}
