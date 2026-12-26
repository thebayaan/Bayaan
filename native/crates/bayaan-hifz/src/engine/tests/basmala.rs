//! Tests of a surah followed at once by a Basmala.

use super::*;

// @ai-start
#[test]
fn a_wrong_last_word_is_marked_when_a_basmala_follows_at_once() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let mut said = ikhlas_with_a_wrong_end(&ref_idx);
    said.extend(basmala(&ref_idx));
    let raised = say(&mut pipe, &said);
    assert!(!pipe.is_locked());

    let end = (112, 4, last_word_of_ikhlas(&ref_idx));
    assert_eq!(marked(&pipe), [end]);
    assert!(
        raised
            .iter()
            .any(|e| (e.surah, e.ayah, e.word_in_ayah) == end),
        "{raised:?}"
    );
    let _ = say(&mut pipe, &nas(&ref_idx));
    assert!(pipe.is_locked());
    assert_eq!(marked(&pipe), [end]);
}

#[test]
fn sounds_between_a_surah_and_a_basmala_mark_nothing() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    let mut pipe = free_take(&ref_idx);
    let mut said = ikhlas(&ref_idx, false);
    said.extend("شuخuغuصuط".chars().filter_map(crate::tokens::id_of));
    said.extend(basmala(&ref_idx));
    let _ = say(&mut pipe, &said);
    assert!(!pipe.is_locked());
    assert_eq!(marked(&pipe), []);
}

#[test]
fn a_check_still_waiting_at_a_basmala_is_not_lost() {
    let ref_idx = Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("ref"));
    for answered in [true, false] {
        let mut pipe = HifzPipeline::new_free_follow_v1(
            Arc::clone(&ref_idx),
            Arc::new(IdentifyIndex::build(&ref_idx)),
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
        let mut said = ikhlas_with_a_wrong_end(&ref_idx);
        said.extend(basmala(&ref_idx));
        let requests = feed(&mut pipe, &slow_logits_for(&said));
        assert!(!pipe.is_locked());
        let word = last_word_of_ikhlas(&ref_idx);
        let check = requests
            .iter()
            .find(|r| (r.ayah, r.word_in_ayah) == (4, word))
            .expect("the last word is checked");

        if answered {
            let _ = pipe.judge_fail_open(check.word_index);
            assert_eq!(marked(&pipe), [(112, 4, word)]);
        }
        let _ = feed(&mut pipe, &slow_logits_for(&nas(&ref_idx)));
        assert!(pipe.is_locked());
        assert_eq!(marked(&pipe), [(112, 4, word)], "answered {answered}");
    }
}
// @ai-end
