//! Tests of dismissals, reports and marks across passages.

use super::*;

// @ai-start
#[test]
fn a_dismissal_holds_after_the_reader_starts_the_surah_again() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
    let index = passage_index(&pipe, 112, 3, 1);
    let _ = pipe.dismiss_mistake_with_kind(index, false);
    assert_eq!(pipe.dismissed_mistakes().len(), 1);

    let _ = say(&mut pipe, &basmala(&ref_idx));
    assert!(!pipe.is_locked());
    let raised = say(&mut pipe, &ikhlas(&ref_idx, true));
    assert!(pipe.is_locked());

    let slipped =
        |e: &MistakeLogEntry| (e.surah, e.ayah, e.word_in_ayah) == (112, 3, 1) && !e.dismissed;
    assert!(!raised.iter().any(slipped), "{raised:?}");
    let summary = pipe.finish().summary;
    assert!(!summary.mistake_log.iter().any(slipped));
    assert_eq!(pipe.dismissed_mistakes().len(), 1);
}

#[test]
fn a_mistake_shown_during_a_pcm_step_is_reported_by_the_next_diff() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 5));
    let _ = pipe.push_pcm(&voiced_pcm(20.0));
    let requests = feed(
        &mut pipe,
        &slow_logits_for(&recited(&ref_idx, 0..9, &[2], &[])),
    );
    assert!(requests.iter().any(|r| r.word_index == 2), "word 2 waits");

    // The check times out inside the next audio step.
    let _ = pipe.push_pcm(&voiced_pcm(2.5));
    assert_eq!(pipe.snapshot()[2].status, WordStatus::Mistake);

    let now = pipe.audio_clock_ms();
    let diff = pipe.expire_timed_out_checks(now);
    assert!(
        diff.new_mistakes.iter().any(|m| m.index == 2),
        "{:?}",
        diff.new_mistakes
    );
    assert!(pipe.expire_timed_out_checks(now).new_mistakes.is_empty());
}

#[test]
fn reading_a_word_again_in_a_later_passage_corrects_its_mark() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let mark_of = |pipe: &HifzPipeline| {
        pipe.active_marks()
            .into_iter()
            .find(|m| (m.surah, m.ayah, m.word) == (112, 3, 1))
            .expect("mark on 112:3 word 1")
            .status
    };
    let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
    assert_eq!(mark_of(&pipe), WordMarkStatus::Mistake);

    let _ = say(&mut pipe, &basmala(&ref_idx));
    assert!(!pipe.is_locked());
    let _ = say(&mut pipe, &ikhlas(&ref_idx, false));
    let summary = pipe.finish().summary;

    assert_eq!(mark_of(&pipe), WordMarkStatus::Corrected);
    let logged = summary
        .mistake_log
        .iter()
        .find(|e| (e.surah, e.ayah, e.word_in_ayah) == (112, 3, 1))
        .expect("log row");
    assert!(logged.resolved);
}

#[test]
fn a_peek_while_finding_the_place_does_not_lock() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let phonemes = |from: (u16, u16), to: (u16, u16)| -> Vec<u8> {
        let (a, b) = ref_idx.passage_range(from, to).expect("range");
        (a..b)
            .flat_map(|g| ref_idx.primary_form(g).iter().copied())
            .collect()
    };
    let _ = say(&mut pipe, &phonemes((112, 1), (112, 2)));
    let _ = say(&mut pipe, &basmala(&ref_idx));
    assert!(!pipe.is_locked());
    let before = pipe.revealed_through();

    assert!(pipe.peek_next_word().is_empty());

    assert!(!pipe.is_locked());
    assert_eq!(pipe.current_verse_location(), None);
    assert!(pipe.revealed_through() > before);
    assert_eq!(pipe.summary().peeks, 1);

    let _ = say(&mut pipe, &phonemes((114, 1), (114, 2)));
    assert!(pipe.is_locked());
    assert_eq!(pipe.snapshot()[0].surah, 114);
    assert_eq!(pipe.summary().peeks, 1);
}

#[test]
fn a_word_peeked_before_the_lock_counts_as_peeked() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    // The take's hint is 1:1: the whole ayah, then the first word of the next.
    let _ = pipe.peek_next_ayah();
    let _ = pipe.peek_next_word();
    assert!(!pipe.is_locked());

    let (from, to) = ref_idx.passage_range((1, 1), (1, 2)).expect("1:1..1:2");
    let fatiha: Vec<u8> = (from..to)
        .flat_map(|g| ref_idx.primary_form(g).iter().copied())
        .collect();
    let _ = say(&mut pipe, &fatiha);
    assert!(pipe.is_locked());

    let peeked: Vec<bool> = pipe.snapshot().iter().take(6).map(|w| w.peeked).collect();
    assert_eq!(peeked, [true, true, true, true, true, false]);
    assert_eq!(pipe.summary().peeks, 2);
}

/// A checking free-recitation take on 112 with a second model whose audio is already in.
fn judged_free_take(ref_idx: &Arc<ReferenceIndex>) -> HifzPipeline {
    let mut pipe = HifzPipeline::new_free_follow_v1(
        Arc::clone(ref_idx),
        Arc::new(IdentifyIndex::build(ref_idx)),
        Some((112, 1)),
        vec![(112, 1)],
        true,
        true,
        true,
        Arc::new(AlternativesTable::default()),
        Arc::new(V1Constants::default()),
        Arc::new(FollowerConstants::default()),
    );
    let _ = pipe.push_pcm(&voiced_pcm(30.0));
    pipe
}

#[test]
fn dismissing_an_earlier_passages_mark_holds_in_the_current_one() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let _ = say(&mut pipe, &ikhlas(&ref_idx, true));
    let _ = say(&mut pipe, &basmala(&ref_idx));
    let _ = say(&mut pipe, &passage(&ref_idx, (112, 1), (112, 2)));
    assert!(pipe.is_locked());
    // The first reading's mark still shows; it is dismissed before the word is read again.
    let index = passage_index(&pipe, 112, 3, 1);
    let _ = pipe.dismiss_mistake_with_kind(index, false);
    assert!(marked(&pipe).is_empty());

    let slipped = ikhlas(&ref_idx, true);
    let rest = slipped[passage(&ref_idx, (112, 1), (112, 2)).len()..].to_vec();
    let raised = say(&mut pipe, &rest);

    assert!(raised.is_empty(), "{raised:?}");
    assert_eq!(pipe.snapshot()[index as usize].status, WordStatus::Revealed);
    assert_eq!(pipe.finish().summary.wrong, 0);
}

#[test]
fn a_mistake_reported_after_the_passage_changed_names_no_other_word() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = judged_free_take(&ref_idx);
    let mut said = ikhlas_with_a_wrong_end(&ref_idx);
    said.extend(basmala(&ref_idx));
    let _ = feed(&mut pipe, &slow_logits_for(&said));
    let end = (112, 4, last_word_of_ikhlas(&ref_idx));

    // The lock on the next surah shows the unanswered check.
    let raised: Vec<MistakeLogEntry> = slow_logits_for(&nas(&ref_idx))
        .chunks(VOCAB_SIZE * 8)
        .flat_map(|chunk| pipe.push_ctc_logits(chunk).new_mistakes)
        .collect();

    let e = raised
        .iter()
        .find(|e| (e.surah, e.ayah, e.word_in_ayah) == end)
        .expect("raised at the lock");
    assert!(
        pipe.snapshot().iter().all(|w| w.index != e.index),
        "index {} is a word of the new passage",
        e.index
    );
}

#[test]
fn a_step_that_loses_the_lock_leaves_its_mistakes_to_the_next() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let mut said = ikhlas_with_a_wrong_end(&ref_idx);
    said.extend(basmala(&ref_idx));
    said.extend(nas(&ref_idx));
    let mut raised = Vec::new();
    for chunk in ctc_logits_for(&said).chunks(VOCAB_SIZE * 8) {
        let was_locked = pipe.is_locked();
        let diff = pipe.push_ctc_logits(chunk);
        if was_locked && !pipe.is_locked() {
            // The apps clear the page here and read nothing else of this diff.
            assert!(diff.new_mistakes.is_empty(), "{:?}", diff.new_mistakes);
        }
        raised.extend(diff.new_mistakes);
    }
    let end = (112, 4, last_word_of_ikhlas(&ref_idx));
    assert!(
        raised
            .iter()
            .any(|e| (e.surah, e.ayah, e.word_in_ayah) == end),
        "{raised:?}"
    );
}

#[test]
fn no_words_are_reported_while_the_place_is_being_found() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = judged_free_take(&ref_idx);
    let mut said = ikhlas_with_a_wrong_end(&ref_idx);
    said.extend(basmala(&ref_idx));
    let requests = feed(&mut pipe, &slow_logits_for(&said));
    assert!(!pipe.is_locked());
    let word = last_word_of_ikhlas(&ref_idx);
    let check = requests
        .iter()
        .find(|r| (r.ayah, r.word_in_ayah) == (4, word))
        .expect("the last word is checked");

    // The apps emptied the page at the basmala: an update now would be a lone word on it.
    let answer = pipe.judge_fail_open(check.word_index);
    assert!(answer.word_updates.is_empty(), "{:?}", answer.word_updates);
    assert_eq!(marked(&pipe), [(112, 4, word)]);
    let dismissed = pipe.dismiss_mistake_with_kind(check.word_index, false);
    assert!(dismissed.word_updates.is_empty());
    assert!(marked(&pipe).is_empty());
    assert!(pipe.set_hide_text(false).is_empty());
    assert!(pipe.set_mode(HifzMode::HideAll).is_empty());
}

#[test]
fn going_back_to_the_first_ayah_keeps_the_later_ones_in_the_take() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 3));
    let _ = feed(
        &mut pipe,
        &ctc_logits_for(&recited(&ref_idx, 0..10, &[], &[])),
    );
    assert_eq!(pipe.summary().attempted, 10);
    let again = ctc_logits_for(&recited(&ref_idx, 0..4, &[], &[]));
    let mut restarted = false;
    for chunk in again.chunks(VOCAB_SIZE * 8) {
        restarted |= pipe.push_ctc_logits(chunk).restarted_at.is_some();
    }
    assert!(restarted);
    assert_eq!(pipe.snapshot()[9].status, WordStatus::Pending);

    let ayahs =
        |summary: &SessionSummary| -> Vec<u16> { summary.ayahs.iter().map(|a| a.ayah).collect() };
    let summary = pipe.finish().summary;
    assert_eq!(ayahs(&summary), [1, 2, 3], "{summary:?}");
    assert_eq!(
        (summary.attempted, summary.correct),
        (10, 10),
        "{summary:?}"
    );

    // With an earlier passage in the take the report is put together from the archive.
    pipe.take_archive.peeks = 1;
    assert_eq!(ayahs(&pipe.summary()), [1, 2, 3]);
    assert_eq!(pipe.summary().attempted, 10);
    pipe.archive_current_session();
    assert_eq!(pipe.take_archive.word_outcomes.len(), 10);
}

#[test]
fn a_later_passage_leaves_a_standing_mark_as_it_was() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = second_look_pipe(&ref_idx, (1, 3));
    let flag = |pipe: &mut HifzPipeline, kind, at_ms| {
        let event = AlignEvent::Mistake(MistakeEvent {
            index: 2,
            kind,
            confidence: 0.9,
            start_frame: 0,
            end_frame: 4,
        });
        pipe.session.apply(&[event], at_ms, &mut Vec::new());
    };
    flag(&mut pipe, MistakeKind::Wrong, 100);
    pipe.archive_current_session();
    pipe.session = HifzSession::new_follow(&ref_idx, 0, 10, true);
    flag(&mut pipe, MistakeKind::Omitted, 200);

    let check = |pipe: &HifzPipeline| {
        let marks = pipe.active_marks();
        assert_eq!(marks.len(), 1, "{marks:?}");
        assert_eq!(
            (marks[0].kind, marks[0].since_ms),
            (WordMarkKind::Wrong, 100)
        );
        let log = pipe.summary().mistake_log;
        assert_eq!(log.len(), 1, "{log:?}");
        assert_eq!(log[0].kind, MistakeKind::Wrong);
    };
    check(&pipe);
    pipe.archive_current_session();
    pipe.session = HifzSession::new_follow(&ref_idx, 0, 10, true);
    check(&pipe);
}
// @ai-end
