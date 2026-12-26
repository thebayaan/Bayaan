use super::*;
use crate::tokens::{char_of, id_of};

const MINI: &[u8] = include_bytes!("../../tests/fixtures/ref-mini.json");

pub(crate) fn reference() -> Arc<ReferenceIndex> {
    Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"))
}

/// Phonemes a perfect reader's ASR would emit for passage words `[a, b)` (connected speech).
pub(crate) fn speak(r: &ReferenceIndex, a: u32, b: u32) -> Vec<u8> {
    (a..b)
        .flat_map(|g| r.primary_form(g).iter().copied())
        .collect()
}

pub(crate) fn tokens_from(ids: &[u8], start_frame: u32) -> Vec<DecodedToken> {
    ids.iter()
        .enumerate()
        .map(|(i, &id)| DecodedToken {
            id,
            start_frame: start_frame + i as u32 * 2,
            end_frame: start_frame + i as u32 * 2,
            conf: 0.95,
        })
        .collect()
}

fn statuses(a: &Aligner) -> Vec<WordStatus> {
    (0..a.word_count()).map(|i| a.status(i)).collect()
}

fn fatiha(r: &Arc<ReferenceIndex>, cfg: AlignerConfig) -> Aligner {
    let (s, e) = r.passage_range((1, 1), (1, 7)).expect("range");
    Aligner::new(Arc::clone(r), s, e, cfg)
}

fn feed(a: &mut Aligner, ids: &[u8], frame: u32, out: &mut Vec<AlignEvent>) {
    for chunk in ids.chunks(5) {
        let toks = tokens_from(chunk, frame);
        a.push_tokens(&toks, out);
    }
}

#[test]
fn exact_recitation_reveals_every_word_in_order() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut out = Vec::new();
    feed(&mut a, &speak(&r, 0, 29), 0, &mut out);
    a.finish(&mut out);
    assert!(
        statuses(&a).iter().all(|s| *s == WordStatus::Revealed),
        "{:?}",
        statuses(&a)
    );
    assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
    assert_eq!(a.cursor(), 29);
}

#[test]
fn reveals_progressively_with_current_marker() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut out = Vec::new();
    // First ayah (4 words) + start of second.
    feed(&mut a, &speak(&r, 0, 6), 0, &mut out);
    let st = statuses(&a);
    assert_eq!(&st[..4], &[WordStatus::Revealed; 4]);
    assert!(st[4..].contains(&WordStatus::Current));
    assert_eq!(st[28], WordStatus::Pending);
    assert!(out.iter().any(|e| matches!(e, AlignEvent::Word(_))));
}

#[test]
fn dropped_vowels_and_confusable_letters_are_tolerated() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut ids = speak(&r, 0, 12);
    // Drop every 4th vowel, swap one ء for ع.
    let mut k = 0;
    ids.retain(|&t| {
        if crate::tokens::is_vowel(t) {
            k += 1;
            k % 4 != 0
        } else {
            true
        }
    });
    let hamza = id_of('ء').expect("hamza");
    let ain = id_of('ع').expect("ain");
    for t in &mut ids {
        if *t == hamza {
            *t = ain;
            break;
        }
    }
    let mut out = Vec::new();
    feed(&mut a, &ids, 0, &mut out);
    a.finish(&mut out);
    assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
    assert!(
        statuses(&a)[..12]
            .iter()
            .all(|s| *s == WordStatus::Revealed)
    );
}

#[test]
fn omitted_word_is_skipped_and_reader_continues() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut ids = speak(&r, 0, 2);
    ids.extend(speak(&r, 3, 12)); // skip word 2 (الرحمن)
    let mut out = Vec::new();
    feed(&mut a, &ids, 0, &mut out);
    a.finish(&mut out);
    let st = statuses(&a);
    assert_eq!(st[2], WordStatus::Skipped, "{st:?}");
    assert_eq!(st[0], WordStatus::Revealed);
    assert_eq!(st[3], WordStatus::Revealed);
    assert_eq!(st[11], WordStatus::Revealed);
    assert!(
        a.mistakes()
            .iter()
            .any(|m| m.index == 2 && m.kind == MistakeKind::Omitted)
    );
}

#[test]
fn wrong_word_is_a_mistake_but_neighbours_stay_correct() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut ids = speak(&r, 0, 2);
    // Replace word 2 with the phonemes of a different word (الحمد, ayah 2 word 0).
    ids.extend(speak(&r, 4, 5));
    ids.extend(speak(&r, 3, 12));
    let mut out = Vec::new();
    feed(&mut a, &ids, 0, &mut out);
    a.finish(&mut out);
    let st = statuses(&a);
    assert_eq!(st[2], WordStatus::Mistake, "{st:?}");
    assert_eq!(st[1], WordStatus::Revealed);
    assert_eq!(st[3], WordStatus::Revealed);
}

#[test]
fn restart_recovers_and_resolves_earlier_mistake() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut out = Vec::new();
    // First attempt: word 2 wrong, continue to word 8.
    let mut ids = speak(&r, 0, 2);
    ids.extend(speak(&r, 4, 5));
    ids.extend(speak(&r, 3, 9));
    feed(&mut a, &ids, 0, &mut out);
    // Restart from the beginning, now correct up to word 12.
    feed(&mut a, &speak(&r, 0, 12), 1000, &mut out);
    a.finish(&mut out);
    let st = statuses(&a);
    assert!(out.iter().any(|e| matches!(e, AlignEvent::Restart { .. })));
    assert_eq!(st[2], WordStatus::Revealed, "{st:?}");
    assert!(
        a.mistakes().iter().all(|m| m.resolved),
        "{:?}",
        a.mistakes()
    );
    assert_eq!(st[11], WordStatus::Revealed);
}

#[test]
fn far_forward_jump_resyncs_without_false_mistakes() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut out = Vec::new();
    feed(&mut a, &speak(&r, 0, 4), 0, &mut out);
    // Jump to ayah 6 (words 21..).
    feed(&mut a, &speak(&r, 21, 29), 500, &mut out);
    a.finish(&mut out);
    let st = statuses(&a);
    assert_eq!(st[28], WordStatus::Revealed, "{st:?}");
    assert_eq!(st[10], WordStatus::Pending);
    assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
}

#[test]
fn unrelated_noise_marks_nothing() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut out = Vec::new();
    let noise: Vec<u8> = vec![2, 31, 33, 5, 5, 32, 17, 3, 36, 12, 30, 2, 8, 8, 31, 19];
    feed(&mut a, &noise, 0, &mut out);
    assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
    assert!(
        !statuses(&a)
            .iter()
            .any(|s| matches!(s, WordStatus::Mistake | WordStatus::Skipped))
    );
}

#[test]
fn judge_hold_defers_and_confirm_or_dismiss_finalises() {
    let r = reference();
    let cfg = AlignerConfig {
        hold_for_judge: true,
        ..AlignerConfig::default()
    };
    let mut a = fatiha(&r, cfg);
    let mut out = Vec::new();
    let mut ids = speak(&r, 0, 2);
    ids.extend(speak(&r, 4, 5));
    ids.extend(speak(&r, 3, 12));
    feed(&mut a, &ids, 0, &mut out);
    a.finish(&mut out);
    assert!(
        out.iter()
            .any(|e| matches!(e, AlignEvent::Suspect(m) if m.index == 2))
    );
    assert!(a.mistakes().is_empty());
    assert_eq!(a.held().len(), 1);
    let mut out2 = Vec::new();
    a.confirm(2, &mut out2);
    assert_eq!(a.status(2), WordStatus::Mistake);
    assert_eq!(a.mistakes().len(), 1);
    // Dismissal path on a fresh aligner.
    let mut b = fatiha(&r, cfg);
    let mut o = Vec::new();
    feed(&mut b, &ids, 0, &mut o);
    b.finish(&mut o);
    b.dismiss(2, &mut o);
    assert_eq!(b.status(2), WordStatus::Revealed);
    assert!(b.mistakes().is_empty());
}

#[test]
fn similarity_prefers_matching_forms() {
    let a: Vec<u8> = "لAهi".chars().filter_map(id_of).collect();
    let b: Vec<u8> = "ءaلAهi".chars().filter_map(id_of).collect();
    assert!(similarity(&a, &a) > 0.99);
    assert!(similarity(&a, &b) < similarity(&a, &a));
    assert_eq!(char_of(a[0]), Some('ل'));
}

#[test]
fn check_mistakes_false_follows_and_reveals_with_zero_mistakes_or_suspects() {
    let r = reference();
    let extra = r.primary_form(r.ayah_word_range(114, 5).expect("114:5").0 + 1);
    let wrong_tok = r.primary_form(r.ayah_word_range(112, 3).expect("112:3").0);

    // Build three distinct mistake cases (wrong, omitted, added + trailing noise) and verify
    // EACH one produces a real mistake when `check_mistakes = true`, then produces ZERO
    // mistakes/suspects and normal reveal/cursor progression when `check_mistakes = false`!
    let mut wrong_ids = speak(&r, 0, 2);
    wrong_ids.extend_from_slice(wrong_tok); // wrong word 2
    wrong_ids.extend(speak(&r, 3, 8));

    let mut omitted_ids = speak(&r, 0, 2);
    omitted_ids.extend(speak(&r, 3, 8)); // omitted word 2

    let mut added_ids = speak(&r, 0, 2);
    added_ids.extend_from_slice(extra); // added word before word 2
    added_ids.extend(speak(&r, 2, 8));
    added_ids.extend_from_slice(extra); // trailing unaligned noise after word 7

    let cases = [
        ("wrong", wrong_ids, MistakeKind::Wrong),
        ("omitted", omitted_ids, MistakeKind::Omitted),
        ("added", added_ids, MistakeKind::Added),
    ];

    for (label, ids, expected_kind) in &cases {
        // Baseline control (`check_mistakes = true`): proves this input triggers a real mistake.
        let mut baseline = fatiha(&r, AlignerConfig::default());
        let mut base_out = Vec::new();
        feed(&mut baseline, ids, 0, &mut base_out);
        baseline.finish(&mut base_out);
        assert!(
            baseline.mistakes().iter().any(|m| m.kind == *expected_kind),
            "{label}: control with check_mistakes=true must detect {expected_kind:?}, got {:?}",
            baseline.mistakes()
        );

        // Under test (`check_mistakes = false`, with both `hold_for_judge = false` & `true`):
        for hold in [false, true] {
            let cfg = AlignerConfig {
                check_mistakes: false,
                hold_for_judge: hold,
                ..AlignerConfig::default()
            };
            let mut a = fatiha(&r, cfg);
            let mut out = Vec::new();
            feed(&mut a, ids, 0, &mut out);
            a.finish(&mut out);

            assert!(
                !out.iter()
                    .any(|e| matches!(e, AlignEvent::Mistake(_) | AlignEvent::Suspect(_))),
                "{label} (hold={hold}): check_mistakes=false must emit zero Mistake/Suspect events"
            );
            assert!(
                a.mistakes().is_empty(),
                "{label} (hold={hold}): mistakes not empty"
            );
            assert!(a.held().is_empty(), "{label} (hold={hold}): held not empty");
            let st = statuses(&a);
            assert!(
                !st.iter()
                    .any(|s| matches!(s, WordStatus::Mistake | WordStatus::Skipped)),
                "{label} (hold={hold}): no word may be Mistake/Skipped, got {st:?}"
            );
            assert_eq!(st[0], WordStatus::Revealed, "{label} (hold={hold})");
            assert_eq!(st[7], WordStatus::Revealed, "{label} (hold={hold})");
            assert_eq!(
                st[8],
                WordStatus::Current,
                "{label} (hold={hold}): trailing noise must not reveal unrecited word 8"
            );
            assert_eq!(a.cursor(), 8, "{label} (hold={hold})");
        }
    }
}

// @ai-start
fn passage(r: &Arc<ReferenceIndex>, from: (u16, u16), to: (u16, u16)) -> (Aligner, u32) {
    let (s, e) = r.passage_range(from, to).expect("range");
    (
        Aligner::new(Arc::clone(r), s, e, AlignerConfig::default()),
        s,
    )
}

/// Feeds each take in turn, pausing between them when `pause`, then finishes.
fn recite(a: &mut Aligner, takes: &[Vec<u8>], pause: bool) -> Vec<AlignEvent> {
    let mut out = Vec::new();
    for (n, ids) in takes.iter().enumerate() {
        if pause && n > 0 {
            a.on_pause(&mut out);
        }
        feed(a, ids, n as u32 * 1000, &mut out);
    }
    a.finish(&mut out);
    out
}

fn marked(a: &Aligner) -> Vec<(u32, MistakeKind)> {
    a.mistakes()
        .iter()
        .filter(|m| !m.resolved)
        .map(|m| (m.index, m.kind))
        .collect()
}

fn restarts(out: &[AlignEvent]) -> Vec<u32> {
    out.iter()
        .filter_map(|e| match e {
            AlignEvent::Restart { index } => Some(*index),
            _ => None,
        })
        .collect()
}

fn all_revealed(a: &Aligner) -> bool {
    statuses(a).iter().all(|s| *s == WordStatus::Revealed)
}

#[test]
fn rereading_the_last_words_after_a_pause_marks_nothing() {
    let r = reference();
    for (to, cut, resume) in [((1, 7), 4, 2), ((2, 5), 10, 8)] {
        let from = (to.0, 1);
        let (mut a, s) = passage(&r, from, to);
        let end = s + a.word_count() as u32;
        let takes = [speak(&r, s, s + cut), speak(&r, s + resume, end)];
        recite(&mut a, &takes, true);
        assert!(marked(&a).is_empty(), "{to:?}: {:?}", marked(&a));
        assert!(all_revealed(&a), "{to:?}: {:?}", statuses(&a));
    }
}

#[test]
fn a_resumed_word_with_its_opening_gone_is_not_judged_again() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    recite(&mut a, &[speak(&r, 0, 9), speak(&r, 5, 29)], false);
    assert!(marked(&a).is_empty(), "{:?}", marked(&a));
    assert!(all_revealed(&a), "{:?}", statuses(&a));
}

/// A passage in which 1:2 recurs after every other ayah, as a refrain does.
fn refrain() -> Arc<ReferenceIndex> {
    let doc: serde_json::Value = serde_json::from_slice(MINI).expect("json");
    let order = [
        (112, 1),
        (1, 2),
        (112, 3),
        (1, 2),
        (114, 5),
        (1, 2),
        (114, 6),
    ];
    let ayahs: Vec<serde_json::Value> = order
        .iter()
        .zip(1..)
        .map(|(&(s, a), n)| {
            let mut ayah = doc["ayahs"]
                .as_array()
                .expect("ayahs")
                .iter()
                .find(|x| x["s"] == s && x["a"] == a)
                .expect("ayah")
                .clone();
            ayah["s"] = 1.into();
            ayah["a"] = n.into();
            ayah
        })
        .collect();
    // The loader streams the file and needs the inventory ahead of the ayahs.
    let json = format!(
        r#"{{"inventory":{},"ayahs":{}}}"#,
        doc["inventory"],
        serde_json::Value::from(ayahs)
    );
    Arc::new(ReferenceIndex::from_json_bytes(json.as_bytes()).expect("refrain"))
}

#[test]
fn repeating_a_refrain_restarts_at_its_nearest_copy() {
    let r = refrain();
    let (mut a, _) = passage(&r, (1, 1), (1, 7));
    // The second copy (words 12..16) is read, repeated after a breath, and passed.
    let out = recite(&mut a, &[speak(&r, 0, 16), speak(&r, 12, 28)], true);
    assert!(
        restarts(&out).iter().all(|&i| i >= 12),
        "{:?}",
        restarts(&out)
    );
    assert!(!restarts(&out).is_empty());
    assert!(marked(&a).is_empty(), "{:?}", marked(&a));
    assert!(all_revealed(&a), "{:?}", statuses(&a));
}

#[test]
fn an_omission_before_an_earlier_phrase_is_not_a_restart() {
    let r = reference();
    // 1:2 without its last word, then 1:3, whose two words 1:1 also ends with.
    let mut ids = speak(&r, 0, 7);
    ids.extend(speak(&r, 8, 29));
    for chunk in [4, 5, 11] {
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        for (n, c) in (0..).zip(ids.chunks(chunk)) {
            a.push_tokens(&tokens_from(c, n * chunk as u32 * 2), &mut out);
        }
        a.finish(&mut out);
        assert!(restarts(&out).is_empty(), "{chunk}: {:?}", restarts(&out));
        // The word before the gap can lose its last sounds to the alignment.
        let indexes: Vec<u32> = marked(&a).iter().map(|m| m.0).collect();
        assert!(
            indexes == [7] || indexes == [6, 7],
            "{chunk}: {:?}",
            marked(&a)
        );
    }
}

#[test]
fn repeating_the_words_just_read_is_not_an_added_word() {
    let r = reference();
    // The second case splits the repeated word across the two readings.
    for (to, cut) in [((1, 7), 6), ((2, 5), 16)] {
        let (mut a, s) = passage(&r, (to.0, 1), to);
        let end = s + a.word_count() as u32;
        let mut ids = speak(&r, s, s + cut);
        ids.extend(speak(&r, s + cut - 1, end));
        recite(&mut a, &[ids], false);
        assert!(marked(&a).is_empty(), "{to:?}: {:?}", marked(&a));
    }
}

#[test]
fn a_closing_repeat_of_the_last_word_marks_nothing() {
    let r = reference();
    for cut in 2..29 {
        // A word that comes again just ahead may as well be a skip to it.
        if (cut..(cut + 4).min(29)).any(|g| r.primary_form(g) == r.primary_form(cut - 1)) {
            continue;
        }
        let last = speak(&r, cut - 1, cut);
        let mut run_on = speak(&r, 0, cut);
        run_on.extend(&last);
        // Stopping there, after a breath or not, and going on after a breath.
        let takes = [
            vec![run_on.clone()],
            vec![speak(&r, 0, cut), last],
            vec![run_on, speak(&r, cut, 29)],
        ];
        for (n, take) in takes.iter().enumerate() {
            let mut a = fatiha(&r, AlignerConfig::default());
            recite(&mut a, take, true);
            let read = if n == 2 { 29 } else { cut as usize };
            let what = format!("word {} take {n}", cut - 1);
            assert!(marked(&a).is_empty(), "{what}: {:?}", marked(&a));
            // A short word ahead may show as read on the repeat's sounds.
            let st = statuses(&a);
            assert!(
                st[..read].iter().all(|s| *s == WordStatus::Revealed),
                "{what}: {st:?}"
            );
        }
    }
}

#[test]
fn a_skip_before_the_last_word_said_is_still_marked() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let mut ids = speak(&r, 0, 4);
    ids.extend(speak(&r, 5, 6));
    recite(&mut a, &[ids], false);
    assert_eq!(marked(&a).first().map(|m| m.0), Some(4), "{:?}", marked(&a));
}

#[test]
fn a_foreign_word_before_the_expected_one_is_added_not_a_restart() {
    let r = reference();
    let mut a = fatiha(&r, AlignerConfig::default());
    let foreign = r.ayah_word_range(2, 2).expect("2:2").0 + 6;
    let mut ids = speak(&r, 0, 1);
    ids.extend(speak(&r, foreign, foreign + 1));
    ids.extend(speak(&r, 1, 29));
    let out = recite(&mut a, &[ids], false);
    assert!(restarts(&out).is_empty(), "{:?}", restarts(&out));
    assert_eq!(marked(&a), [(1, MistakeKind::Added)]);
}
// @ai-end
