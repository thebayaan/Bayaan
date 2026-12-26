//! Long free-recitation takes across ayahs, windows and relocations.

use super::*;

#[test]
fn d3_10_mid_ayah_free_lock_advances_cursor_and_verse_location_across_ayahs() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));
    // `2:4` has 12 words in `MINI`. Start reciting MID-AYAH at word 4 (`إِلَيْكَ`..end of `2:4`),
    // then continue into `2:5`. Before fixing D3-10, `session.status[0]` stayed `Current`
    // forever so `session.cursor()` and `current_verse_location()` froze at `(2, 4, 0)`!
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        id_idx,
        Some((2, 3)),
        vec![(2, 3), (2, 4), (2, 5)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );

    let (a4_start, a4_end) = ref_idx.ayah_word_range(2, 4).expect("2:4");
    assert!(a4_end - a4_start >= 10);
    let mid_start = a4_start + 4;
    let mid_ph: Vec<u8> = (mid_start..a4_end)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&mid_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    assert!(pipe.is_locked(), "must lock mid-ayah on 2:4");
    assert_eq!(pipe.locked_ayah(), Some((2, 4)));
    let loc_after_a4 = pipe
        .current_verse_location()
        .expect("locked verse location");
    assert!(
        loc_after_a4 != (2, 4, 0),
        "mid-ayah lock MUST NOT freeze current_verse_location at word 0; got {loc_after_a4:?}"
    );
    // Word 0 of 2:4 must remain Pending (neither Current nor Skipped).
    assert_eq!(pipe.snapshot()[0].status, WordStatus::Pending);

    // Continue into first half of 2:5 -> `current_verse_location()` must advance into 2:5!
    let (a5_start, a5_end) = ref_idx.ayah_word_range(2, 5).expect("2:5");
    let a5_mid = (a5_start + 4).min(a5_end);
    let a5_first_half: Vec<u8> = (a5_start..a5_mid)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&a5_first_half).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let loc_in_a5 = pipe
        .current_verse_location()
        .expect("verse location in 2:5");
    assert_eq!(
        (loc_in_a5.0, loc_in_a5.1),
        (2, 5),
        "cursor must advance across ayah boundary from mid-ayah 2:4 into 2:5, got {loc_in_a5:?}"
    );
    // Finish rest of 2:5 -> cursor advances smoothly through end of 2:5 / into next ayah.
    let a5_second_half: Vec<u8> = (a5_mid..a5_end)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&a5_second_half).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let loc_after_a5 = pipe
        .current_verse_location()
        .expect("verse location after 2:5");
    assert!(
        loc_after_a5 > loc_in_a5,
        "cursor must keep advancing past mid-2:5 ({loc_in_a5:?}), got {loc_after_a5:?}"
    );
    let fin = pipe.finish();
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
}

#[test]
fn d3_11_free_follow_continues_past_60_ayah_and_1500_word_window_caps() {
    // 1. 72 ayahs * 4 words = 288 words -> exceeds `FREE_FOLLOW_MAX_AYAT = 60`!
    let bytes_ayah_cap = synthetic_long_corpus_json(2, 72, 4);
    let ref_60 = Arc::new(ReferenceIndex::from_json_bytes(&bytes_ayah_cap).expect("ref 72"));
    let id_60 = Arc::new(IdentifyIndex::build(&ref_60));
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_60),
        id_60,
        Some((2, 1)),
        vec![(2, 1), (2, 2)],
        true,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );

    let mut saw_initial_60_cap = false;
    let mut saw_rolled_window = false;
    for a in 1..=72u16 {
        let (s, e) = ref_60.ayah_word_range(2, a).expect("ayah range");
        let ph: Vec<u8> = (s..e)
            .flat_map(|g| ref_60.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 8) {
            let _ = pipe.push_ctc_logits(chunk);
        }
        if pipe.is_locked() {
            let snap = pipe.snapshot();
            if a <= 10 && snap.last().is_some_and(|w| w.ayah == 60) {
                saw_initial_60_cap = true;
            }
            if snap.last().is_some_and(|w| w.ayah > 60) {
                saw_rolled_window = true;
            }
        }
    }
    assert!(
        saw_initial_60_cap,
        "initial free-follow window should start capped at 60 ayahs"
    );
    assert!(
        saw_rolled_window,
        "free-follow window MUST automatically extend past ayah 60"
    );
    let loc = pipe.current_verse_location().expect("still locked at end");
    assert!(
        loc.0 == 2 && loc.1 >= 70,
        "tracking must continue through ayah 72 instead of freezing at 60, got {loc:?}"
    );
    let fin = pipe.finish();
    assert_eq!(
        fin.summary.ayahs.len(),
        72,
        "all 72 recited ayahs (pre- and post-rollover) must be preserved"
    );
    assert_eq!(fin.summary.correct, 72 * 4);
    assert_eq!(fin.summary.wrong, 0);
    assert_eq!(fin.summary.skipped, 0);
    assert!(
        pipe.revealed_through()
            .is_some_and(|r| r.surah == 2 && r.ayah == 72),
        "Hide-Text revealed_through must advance continuously to ayah 72, got {:?}",
        pipe.revealed_through()
    );

    // 2. 24 ayahs * 80 words = 1,920 words -> exceeds `FREE_FOLLOW_MAX_WORDS = 1_500`!
    let bytes_word_cap = synthetic_long_corpus_json(3, 24, 80);
    let ref_words = Arc::new(ReferenceIndex::from_json_bytes(&bytes_word_cap).expect("ref 1920w"));
    let id_words = Arc::new(IdentifyIndex::build(&ref_words));
    let mut pipe_w = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_words),
        id_words,
        Some((3, 1)),
        vec![(3, 1)],
        false,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let mut saw_word_cap = false;
    let mut saw_word_roll = false;
    for a in 1..=24u16 {
        let (s, e) = ref_words.ayah_word_range(3, a).expect("ayah range");
        let ph: Vec<u8> = (s..e)
            .flat_map(|g| ref_words.primary_form(g).iter().copied())
            .collect();
        for chunk in ctc_logits_for(&ph).chunks(VOCAB_SIZE * 16) {
            let _ = pipe_w.push_ctc_logits(chunk);
        }
        if pipe_w.is_locked() {
            let snap = pipe_w.snapshot();
            if a <= 5 && snap.last().is_some_and(|w| w.ayah < 24) {
                saw_word_cap = true;
            }
            if snap.last().is_some_and(|w| w.ayah == 24) {
                saw_word_roll = true;
            }
        }
    }
    assert!(saw_word_cap, "initial window should honor 1,500-word cap");
    assert!(
        saw_word_roll,
        "window must roll forward past 1,500-word cap"
    );
    let loc_w = pipe_w.current_verse_location().expect("locked at 3:24");
    assert_eq!((loc_w.0, loc_w.1), (3, 24));
    let fin_w = pipe_w.finish();
    assert_eq!(fin_w.summary.ayahs.len(), 24);
    assert_eq!(fin_w.summary.wrong, 0);
    assert_eq!(fin_w.summary.skipped, 0);
}

#[test]
fn d3_12_mid_take_basmala_and_relocation_preserve_prior_ayahs_mistakes_peeks_and_hide_text() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let id_idx = Arc::new(IdentifyIndex::build(&ref_idx));

    // Start with Hide-Text ON and mistake checking ON.
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(&ref_idx),
        Arc::clone(&id_idx),
        Some((1, 1)),
        vec![(1, 1), (1, 2), (1, 3)],
        true,
        true,
        false,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );

    // 1. Recite 1:1 + 1:2 cleanly (locks onto 1:1), then peek 1 word, then recite 1:3 with a
    //    real mistake on word 0 (`ٱلرَّحْمَـٰنِ`) + clean word 1 + clean 1:4!
    let (f0, f2) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
    let f12_ph: Vec<u8> = (f0..f2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&f12_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    assert!(pipe.is_locked());
    let peeked = pipe.peek_next_word();
    assert!(!peeked.is_empty());
    assert_eq!(pipe.summary().peeks, 1);

    let (a3_start, a4_end) = ref_idx.passage_range((1, 3), (1, 4)).expect("1:3..1:4");
    let mut a34_ph = Vec::new();
    for g in a3_start..a4_end {
        if g == a3_start + 1 {
            // Deliberately mispronounce word 1 of 1:3 (`ٱلرَّحِيمِ` -> `قaتuفaض`)
            a34_ph.extend("قaتuفaض".chars().filter_map(crate::tokens::id_of));
        } else {
            a34_ph.extend_from_slice(ref_idx.primary_form(g));
        }
    }
    for chunk in ctc_logits_for(&a34_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    let pre_marks = pipe.active_marks();
    assert!(
        pre_marks.iter().any(|m| m.surah == 1 && m.ayah == 3),
        "expected genuine mistake on 1:3 before Surah switch, got {pre_marks:?}"
    );
    let pre_revealed = pipe.revealed_through();
    assert!(pre_revealed.is_some());

    // 2. Mid-take Basmala drops lock cleanly -> prior Surah 1 ayahs, marks, peeks, and
    //    Hide-Text `revealed_through` MUST ALL SURVIVE!
    let (b0, b1) = ref_idx.ayah_word_range(1, 1).expect("1:1");
    let basmala_ph: Vec<u8> = (b0..b1)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&basmala_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    assert!(!pipe.is_locked(), "mid-take Basmala must drop lock");
    let mid_summary = pipe.summary();
    assert!(
        mid_summary
            .ayahs
            .iter()
            .any(|a| a.surah == 1 && a.ayah == 1)
            && mid_summary
                .ayahs
                .iter()
                .any(|a| a.surah == 1 && a.ayah == 2)
            && mid_summary
                .ayahs
                .iter()
                .any(|a| a.surah == 1 && a.ayah == 3),
        "prior ayahs MUST NOT be wiped on mid-take Basmala: {:?}",
        mid_summary.ayahs
    );
    assert_eq!(mid_summary.peeks, 1, "peeks must survive mid-take Basmala");
    assert!(
        pipe.active_marks()
            .iter()
            .any(|m| m.surah == 1 && m.ayah == 3),
        "active marks from Surah 1 must survive mid-take Basmala"
    );
    assert_eq!(
        pipe.revealed_through(),
        pre_revealed,
        "Hide-Text revealed_through must survive mid-take Basmala"
    );

    // 3. Continue into Surah 114 (`114:1..=114:2`) -> live snapshot switches to Surah 114,
    //    while take summary, active marks, peeks, and Hide-Text preserve BOTH Surah 1 & 114!
    let (n0, n2) = ref_idx.passage_range((114, 1), (114, 2)).expect("114:1..2");
    let nas_ph: Vec<u8> = (n0..n2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&nas_ph).chunks(VOCAB_SIZE * 8) {
        let diff = pipe.push_ctc_logits(chunk);
        assert!(
            diff.new_mistakes.is_empty(),
            "must not re-emit archived mistakes as new_mistakes: {:?}",
            diff.new_mistakes
        );
    }
    assert!(pipe.is_locked());
    assert_eq!(pipe.snapshot()[0].surah, 114);
    assert_eq!(pipe.snapshot()[0].ayah, 1);

    // 4. Direct out-of-passage relocation (no Basmala!) from Surah 114 -> Surah 112 (`112:1..2`)
    //    must ALSO preserve Surah 1 + Surah 114 + Surah 112!
    let (i0, i2) = ref_idx.passage_range((112, 1), (112, 2)).expect("112:1..2");
    let ikhlas_ph: Vec<u8> = (i0..i2)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    for chunk in ctc_logits_for(&ikhlas_ph).chunks(VOCAB_SIZE * 8) {
        let _ = pipe.push_ctc_logits(chunk);
    }
    assert!(pipe.is_locked());
    assert_eq!(pipe.snapshot()[0].surah, 112);

    let fin = pipe.finish();
    assert!(
        fin.summary
            .ayahs
            .iter()
            .any(|a| a.surah == 1 && a.ayah == 1),
        "Surah 1:1 must survive both Basmala transition & direct relocation: {:?}",
        fin.summary.ayahs
    );
    assert!(
        fin.summary
            .ayahs
            .iter()
            .any(|a| a.surah == 1 && a.ayah == 3),
        "Surah 1:3 must survive: {:?}",
        fin.summary.ayahs
    );
    assert!(
        fin.summary
            .ayahs
            .iter()
            .any(|a| a.surah == 114 && a.ayah == 1),
        "Surah 114:1 must survive direct relocation to 112: {:?}",
        fin.summary.ayahs
    );
    assert!(
        fin.summary
            .ayahs
            .iter()
            .any(|a| a.surah == 112 && a.ayah == 1),
        "Surah 112:1 must be present: {:?}",
        fin.summary.ayahs
    );
    assert_eq!(fin.summary.peeks, 1);
    assert!(
        fin.summary
            .mistake_log
            .iter()
            .any(|m| m.surah == 1 && m.ayah == 3),
        "Surah 1 mistake must remain in final mistake_log"
    );
    assert!(
        pipe.active_marks()
            .iter()
            .any(|m| m.surah == 1 && m.ayah == 3),
        "Surah 1 mistake must remain in final active_marks"
    );
    assert!(
        pipe.revealed_through().is_some_and(|r| r.surah == 114),
        "monotonic Hide-Text revealed_through must remain at Surah 114: {:?}",
        pipe.revealed_through()
    );
}
