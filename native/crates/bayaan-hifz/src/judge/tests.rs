//! Tests for the second-look judge scoring.

use super::*;

/// Log-probs of a model that says exactly `tokens` with one frame per token + blanks.
fn say(tokens: &[u8], lead: usize, trail: usize) -> (Vec<f32>, usize) {
    let mut seq: Vec<usize> = vec![BLANK; lead];
    for &t in tokens {
        seq.push(usize::from(t));
        seq.push(BLANK);
    }
    seq.extend(std::iter::repeat_n(BLANK, trail));
    let mut lp = Vec::new();
    for &c in &seq {
        let mut row = vec![-12.0f32; VOCAB];
        row[c] = -0.01;
        lp.extend(row);
    }
    (lp, seq.len())
}

fn word(s: &str) -> Vec<u8> {
    s.chars().filter_map(letter_id).collect()
}

#[test]
fn expected_word_fits_and_wrong_word_does_not() {
    let w1 = word("بسم");
    let w2 = word("الله");
    let w3 = word("الرحمن");
    let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
    let mut said = w1.clone();
    said.push(WORD);
    said.extend(&w2);
    said.push(WORD);
    said.extend(&w3);
    let (lp, frames) = say(&said, 3, 3);
    let ok = judge_word(&lp, frames, &words, 1).expect("judged");
    assert!(ok.expected >= -rule::FIT, "{ok:?}");
    assert!(ok.start_frame >= 0 && ok.end_frame >= ok.start_frame);
    assert_eq!(answer(&ok), Answer::Fits);

    let other = word("ملك");
    let mut said2 = w1.clone();
    said2.push(WORD);
    said2.extend(&other);
    said2.push(WORD);
    said2.extend(&w3);
    let (lp2, frames2) = say(&said2, 3, 3);
    let bad = judge_word(&lp2, frames2, &words, 1).expect("judged");
    assert!(bad.expected < -rule::FIT, "{bad:?}");
    assert_ne!(answer(&bad), Answer::Fits);
}

#[test]
fn alternative_causes_wrong_verdict() {
    let w1 = word("قال");
    let w2 = word("نوح");
    let w3 = word("رب");
    let alt = word("لوط");
    let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
    let mut said = w1.clone();
    said.push(WORD);
    said.extend(&alt);
    said.push(WORD);
    said.extend(&w3);
    let (lp, frames) = say(&said, 3, 3);
    let j = judge_word_full(
        &lp,
        frames,
        &words,
        1,
        &[("لوط", &alt)],
        JudgeOptions::default(),
    )
    .expect("judged");
    assert_eq!(j.alternatives.first().map(|a| a.text.as_str()), Some("لوط"));
    assert_eq!(answer(&j), Answer::Wrong);
}

#[test]
fn omitted_word_is_absent() {
    let w1 = word("بسم");
    let w2 = word("الله");
    let w3 = word("الرحمن");
    let words: Vec<&[u8]> = vec![&w1, &w2, &w3];
    let mut said = w1.clone();
    said.push(WORD);
    said.extend(&w3);
    let (lp, frames) = say(&said, 3, 3);
    let j = judge_word(&lp, frames, &words, 1).expect("judged");
    assert_eq!(answer(&j), Answer::Absent, "{j:?}");
}

#[test]
fn cancel_step_keeps_far_too_low_and_inner_letter_changes() {
    assert!(cancel_keeps(None, None));
    assert!(cancel_keeps(Some(-7.0), None));
    assert!(!cancel_keeps(Some(-3.0), None));
    assert!(!cancel_keeps(Some(-3.0), Some(-1.0)));
    assert!(cancel_keeps(Some(-3.0), Some(-4.0)));
}

#[test]
fn inner_gap_detects_changed_letter() {
    let written = word("الرحمن");
    let said = word("الرخمن");
    let (lp, frames) = say(&said, 2, 2);
    let gap = inner_gap(&lp, frames, &written).expect("gap");
    assert!(gap < rule::KEEP_GAP, "{gap}");
    let (lp2, frames2) = say(&written, 2, 2);
    let gap2 = inner_gap(&lp2, frames2, &written).expect("gap");
    assert!(gap2 > rule::KEEP_GAP, "{gap2}");
    assert_eq!(inner_gap(&lp2, frames2, &word("من")), None);
}

#[test]
fn corrupt_row_guard_detects_spoiled_and_nan_rows() {
    let mut lp = vec![-2.0f32; 4 * VOCAB];
    assert_eq!(corrupt_row(&lp, 4, VOCAB), None);
    lp[2 * VOCAB + 5] = -400_000.0;
    assert_eq!(corrupt_row(&lp, 4, VOCAB), Some(2));
    lp[2 * VOCAB + 5] = -2.0;
    lp[VOCAB + 1] = f32::NAN;
    assert_eq!(corrupt_row(&lp, 4, VOCAB), Some(1));
}

#[test]
fn degenerate_inputs_fail_open() {
    let w = word("بسم");
    let words: Vec<&[u8]> = vec![&w];
    assert!(judge_word(&[], 0, &words, 0).is_none());
    assert!(judge_word(&[0.0; 10], 3, &words, 5).is_none());
}

#[test]
fn insertion_score_distinguishes_straight_on_repeat_and_extra_word() {
    let w1 = word("بسم");
    let w2 = word("الله");
    let w3 = word("الرحمن");
    let w4 = word("الرحيم");
    let extra = word("العظيم");
    let left: Vec<&[u8]> = vec![&w1, &w2];
    let right: Vec<&[u8]> = vec![&w3, &w4];

    // 1. Straight-on reading (no extra word) -> low gain (< 10.0)
    let mut straight_seq = w1.clone();
    straight_seq.push(WORD);
    straight_seq.extend(&w2);
    straight_seq.push(WORD);
    straight_seq.extend(&w3);
    straight_seq.push(WORD);
    straight_seq.extend(&w4);
    let (lp_straight, f_straight) = say(&straight_seq, 3, 3);
    let s_straight = insertion_score(&lp_straight, f_straight, &left, &right).expect("score");
    assert!(
        s_straight.gain < 10.0,
        "straight-on reading must have low gain, got {s_straight:?}"
    );

    // 2. Repeating `w2` (`الله`) between `left` and `right` -> high gain, but repeat >= -5.0!
    let mut rep_seq = w1.clone();
    rep_seq.push(WORD);
    rep_seq.extend(&w2);
    rep_seq.push(WORD);
    rep_seq.extend(&w2);
    rep_seq.push(WORD);
    rep_seq.extend(&w3);
    rep_seq.push(WORD);
    rep_seq.extend(&w4);
    let (lp_rep, f_rep) = say(&rep_seq, 3, 3);
    let s_rep = insertion_score(&lp_rep, f_rep, &left, &right).expect("score");
    assert!(
        s_rep.gain >= 10.0,
        "repeated word has extra audio gain, got {s_rep:?}"
    );
    assert!(
        s_rep.repeat >= -5.0,
        "repeat must explain extra audio within repeat_slack, got {s_rep:?}"
    );

    // 3. Genuine unrelated extra word (`العظيم`) -> gain >= 10.0 AND repeat < -5.0!
    let mut extra_seq = w1.clone();
    extra_seq.push(WORD);
    extra_seq.extend(&w2);
    extra_seq.push(WORD);
    extra_seq.extend(&extra);
    extra_seq.push(WORD);
    extra_seq.extend(&w3);
    extra_seq.push(WORD);
    extra_seq.extend(&w4);
    let (lp_extra, f_extra) = say(&extra_seq, 3, 3);
    let s_extra = insertion_score(&lp_extra, f_extra, &left, &right).expect("score");
    assert!(
        s_extra.gain >= 10.0,
        "genuine extra word must have gain >= 10.0, got {s_extra:?}"
    );
    assert!(
        s_extra.repeat < -5.0,
        "genuine extra word must NOT look like a repeat, got {s_extra:?}"
    );
}

#[test]
fn skip_gain_separates_true_skip_from_recited_words() {
    let l1 = word("الرحمن");
    let l2 = word("الرحيم");
    let s1 = word("الحمد");
    let s2 = word("لله");
    let r1 = word("رب");
    let r2 = word("العالمين");
    let left: Vec<&[u8]> = vec![&l1, &l2];
    let said: Vec<&[u8]> = vec![&s1, &s2];
    let resumed: Vec<&[u8]> = vec![&r1, &r2];

    // True skip: reader jumped straight from `الرحمن الرحيم` to `رب العالمين`.
    let mut skipped_seq = l1.clone();
    skipped_seq.push(WORD);
    skipped_seq.extend(&l2);
    skipped_seq.push(WORD);
    skipped_seq.extend(&r1);
    skipped_seq.push(WORD);
    skipped_seq.extend(&r2);
    let (lp_skip, f_skip) = say(&skipped_seq, 3, 3);
    let g_skip = skip_gain(&lp_skip, f_skip, &left, &said, &resumed).expect("skip_gain");
    assert!(
        g_skip >= 15.0,
        "true skipped passage must exceed keep_gain=15.0, got {g_skip}"
    );

    // False skip: reader actually said `الرحمن الرحيم الحمد لله`.
    let mut spoken_seq = l1.clone();
    spoken_seq.push(WORD);
    spoken_seq.extend(&l2);
    spoken_seq.push(WORD);
    spoken_seq.extend(&s1);
    spoken_seq.push(WORD);
    spoken_seq.extend(&s2);
    let (lp_said, f_said) = say(&spoken_seq, 3, 3);
    let g_said = skip_gain(&lp_said, f_said, &left, &said, &resumed).expect("skip_gain");
    assert!(
        g_said < 15.0,
        "recited words must stay well below keep_gain=15.0, got {g_said}"
    );
}
