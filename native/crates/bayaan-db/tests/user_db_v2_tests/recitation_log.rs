// @ai-generated
//! The log of recitation takes.

use super::*;

#[test]
fn recitation_log_v4_handles_added_pk_discriminator_dismissals_and_history() {
    use bayaan_models::{
        RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
        RecitationTakeFlag, RecitationTakePeek, RecitationTakeRecord, RecitationTakeStall,
        RecitationWordResult, RecitationWordResultKind,
    };

    let db = UserDb::open_in_memory().expect("mem db");

    // Empty take (no ayat/flags/peeks/stalls) is dropped just like RecitationLogDatabase.ts.
    let empty_take = RecitationTakeRecord {
        id: "take-empty".into(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 1_000,
        ended_at_ms: 1_500,
        hidden: false,
        stop_reason: "user".into(),
        expected_json: None,
        ayat: vec![],
        flags: vec![],
        peeks: vec![],
        stalls: vec![],
        words: vec![],
    };
    assert!(!db.record_recitation_take(&empty_take).expect("drop empty"));
    assert!(db.get_recitation_take("take-empty").expect("get").is_none());

    // Take 1: contains BOTH a normal word judgment (added=false) AND an 'added' extra-word mark
    // (added=true) on the EXACT SAME (take_id, surah=1, ayah=2, word=3)!
    let take1 = RecitationTakeRecord {
        id: "take-1".into(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 10_000,
        ended_at_ms: 25_000,
        hidden: true,
        stop_reason: "completed".into(),
        expected_json: Some(r#"{"surah":1,"startAyah":1,"endAyah":7}"#.into()),
        ayat: vec![
            RecitationTakeAyah {
                surah: 1,
                ayah: 1,
                confidence: Some(0.98),
            },
            RecitationTakeAyah {
                surah: 1,
                ayah: 2,
                confidence: Some(0.91),
            },
        ],
        flags: vec![RecitationTakeFlag {
            kind: "differentWord".into(),
            surah: 1,
            ayah: 2,
            word: 3,
            source: "word".into(),
        }],
        peeks: vec![RecitationTakePeek {
            surah: 1,
            ayah: 2,
            kind: "word".into(),
            at_ms: 14_000,
        }],
        stalls: vec![RecitationTakeStall {
            surah: 1,
            ayah: 2,
            word_index: 2,
            duration_ms: 3_500,
            at_ms: 15_000,
        }],
        words: vec![
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 16_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 15_500,
                added: true,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 4,
                result: RecitationWordResultKind::Corrected,
                kind: Some(RecitationMistakeKind::Missed),
                hidden: true,
                at_ms: 17_000,
                added: false,
            },
        ],
    };
    assert!(db.record_recitation_take(&take1).expect("record take1"));

    // Verify both coexisting rows on (1, 2, 3) are preserved.
    let word_rows = db.get_recitation_word_results(1, 2).expect("word_results");
    assert_eq!(word_rows.len(), 3);
    assert!(
        word_rows
            .iter()
            .any(|w| w.word == 3 && !w.added && w.kind == Some(RecitationMistakeKind::Wrong))
    );
    assert!(
        word_rows
            .iter()
            .any(|w| w.word == 3 && w.added && w.kind == Some(RecitationMistakeKind::Added))
    );

    // Mistakes query: exclude vs include corrected.
    let mistakes_only = db.list_recitation_mistakes(false, None).expect("mistakes");
    assert_eq!(mistakes_only.len(), 2);
    let with_corrected = db
        .list_recitation_mistakes(true, None)
        .expect("mistakes+corrected");
    assert_eq!(with_corrected.len(), 3);

    // Dismiss ONLY the `added=true` row on (1, 2, 3); `added=false` stays a mistake,
    // and `recitation_takes.payload` is updated atomically!
    assert!(
        db.dismiss_recitation_word("take-1", 1, 2, 3, true)
            .expect("dismiss added")
    );
    let remaining_mistakes = db
        .list_recitation_mistakes(false, None)
        .expect("after dismiss");
    assert_eq!(remaining_mistakes.len(), 1);
    assert!(!remaining_mistakes[0].added);
    assert_eq!(
        remaining_mistakes[0].kind,
        Some(RecitationMistakeKind::Wrong)
    );

    let reloaded = db
        .get_recitation_take("take-1")
        .expect("get_take")
        .expect("exists");
    let added_in_payload = reloaded
        .words
        .iter()
        .find(|w| w.word == 3 && w.added)
        .expect("added");
    let normal_in_payload = reloaded
        .words
        .iter()
        .find(|w| w.word == 3 && !w.added)
        .expect("normal");
    assert_eq!(added_in_payload.result, RecitationWordResultKind::Dismissed);
    assert_eq!(normal_in_payload.result, RecitationWordResultKind::Mistake);

    // takes_since, list_recitation_takes, ayah_history
    let recent = db.list_recitation_takes(10).expect("recent");
    assert_eq!(recent.len(), 1);
    assert_eq!(recent[0].ayat_count, 2);
    assert_eq!(recent[0].flag_count, 1);
    assert_eq!(recent[0].peek_count, 1);
    assert_eq!(recent[0].stall_count, 1);
    assert_eq!(db.recitation_takes_since(10_000).expect("since").len(), 1);
    assert_eq!(
        db.recitation_takes_since(10_001)
            .expect("since after")
            .len(),
        0
    );
    let ayah_hist = db.get_ayah_recitation_history(1, 2, 10).expect("ayah hist");
    assert_eq!(ayah_hist.len(), 1);
    assert!(ayah_hist[0].recited);
    assert_eq!(ayah_hist[0].flags, 1);
    assert_eq!(ayah_hist[0].peeks, 1);
    assert_eq!(ayah_hist[0].stalls, 1);

    // Dismissed flags ("I read it correctly")
    let flag = RecitationShownFlag {
        key: RecitationShownFlag::build_key("differentWord", 1, 2, 3),
        kind: "differentWord".into(),
        surah: 1,
        ayah: 2,
        word: 3,
        total_words: Some(4),
    };
    db.dismiss_recitation_flag(&flag, 26_000)
        .expect("dismiss flag");
    assert_eq!(
        db.list_dismissed_recitation_flags().expect("dismissed"),
        vec!["differentWord:1:2:3".to_owned()]
    );

    // clear_recitation_history wipes everything cleanly.
    db.clear_recitation_history().expect("clear");
    assert!(db.list_recitation_takes(10).expect("takes").is_empty());
    assert!(
        db.list_recitation_mistakes(true, None)
            .expect("mistakes")
            .is_empty()
    );
    assert!(
        db.list_dismissed_recitation_flags()
            .expect("flags")
            .is_empty()
    );
}

#[test]
fn recitation_log_v4_added_pk_independent_dismissal_limit_zero_and_analytics() {
    use bayaan_models::{
        RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
        RecitationTakeFlag, RecitationTakePeek, RecitationTakeRecord, RecitationTakeStall,
        RecitationWordResult, RecitationWordResultKind,
    };

    let db = UserDb::open_in_memory().expect("mem db");

    // Take 1 (Follow): word (1, 2, 2) has BOTH a Wrong mark (`added: false`) AND an Added mark
    // (`added: true`) on the exact same `(take_id, surah, ayah, word)` coordinate!
    let take1 = RecitationTakeRecord {
        id: "take-v4-1".to_owned(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 10_000,
        ended_at_ms: 25_000,
        hidden: true,
        stop_reason: "user".to_owned(),
        expected_json: None,
        ayat: vec![
            RecitationTakeAyah {
                surah: 1,
                ayah: 1,
                confidence: Some(0.99),
            },
            RecitationTakeAyah {
                surah: 1,
                ayah: 2,
                confidence: Some(0.91),
            },
        ],
        flags: vec![RecitationTakeFlag {
            kind: "possible_substitution".to_owned(),
            surah: 1,
            ayah: 2,
            word: 1,
            source: "word".to_owned(),
        }],
        peeks: vec![RecitationTakePeek {
            surah: 1,
            ayah: 2,
            kind: "word".to_owned(),
            at_ms: 14_000,
        }],
        stalls: vec![RecitationTakeStall {
            surah: 1,
            ayah: 2,
            word_index: 1,
            duration_ms: 3_500,
            at_ms: 16_000,
        }],
        words: vec![
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 1,
                result: RecitationWordResultKind::Correct,
                kind: None,
                hidden: true,
                at_ms: 12_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 15_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 15_200,
                added: true,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Corrected,
                kind: Some(RecitationMistakeKind::Missed),
                hidden: true,
                at_ms: 18_000,
                added: false,
            },
        ],
    };
    assert!(db.record_recitation_take(&take1).expect("save take 1"));

    // Take 2 (Practice) started later at 50_000 ms, reciting 1:2 cleanly (overlap for unique_ayat).
    let take2 = RecitationTakeRecord {
        id: "take-v4-2".to_owned(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 50_000,
        ended_at_ms: 62_000,
        hidden: false,
        stop_reason: "completed".to_owned(),
        expected_json: None,
        ayat: vec![RecitationTakeAyah {
            surah: 1,
            ayah: 2,
            confidence: Some(0.98),
        }],
        flags: Vec::new(),
        peeks: Vec::new(),
        stalls: Vec::new(),
        words: vec![RecitationWordResult {
            take_id: "take-v4-2".to_owned(),
            surah: 1,
            ayah: 2,
            word: 2,
            result: RecitationWordResultKind::Correct,
            kind: None,
            hidden: false,
            at_ms: 55_000,
            added: false,
        }],
    };
    assert!(db.record_recitation_take(&take2).expect("save take 2"));

    // `limit = Some(0)` MUST return empty vec (regression check).
    assert!(
        db.list_recitation_mistakes(true, Some(0))
            .expect("limit 0")
            .is_empty()
    );
    assert_eq!(
        db.list_recitation_mistakes(false, None)
            .expect("open")
            .len(),
        2
    );
    assert_eq!(
        db.list_recitation_mistakes(true, None).expect("all").len(),
        3
    );

    // Dismiss ONLY the non-added Wrong mark (`added: false`) on (1, 2, 2):
    // the coexisting `added: true` mark on (1, 2, 2) MUST remain `Mistake`!
    assert!(
        db.dismiss_recitation_word("take-v4-1", 1, 2, 2, false)
            .expect("dismiss added=false")
    );
    let results_after_first = db
        .get_recitation_word_results(1, 2)
        .expect("word results after first dismiss");
    let w2_regular = results_after_first
        .iter()
        .find(|w| w.take_id == "take-v4-1" && w.word == 2 && !w.added)
        .expect("regular row");
    let w2_added = results_after_first
        .iter()
        .find(|w| w.take_id == "take-v4-1" && w.word == 2 && w.added)
        .expect("added row");
    assert_eq!(w2_regular.result, RecitationWordResultKind::Dismissed);
    assert_eq!(w2_added.result, RecitationWordResultKind::Mistake);

    // Payload JSON in `get_recitation_take` must mirror the exact same independent dismissal!
    let reloaded = db
        .get_recitation_take("take-v4-1")
        .expect("get take")
        .expect("exists");
    let p_regular = reloaded
        .words
        .iter()
        .find(|w| w.word == 2 && !w.added)
        .expect("payload regular");
    let p_added = reloaded
        .words
        .iter()
        .find(|w| w.word == 2 && w.added)
        .expect("payload added");
    assert_eq!(p_regular.result, RecitationWordResultKind::Dismissed);
    assert_eq!(p_added.result, RecitationWordResultKind::Mistake);

    // Analytics summary over all takes vs `since_ms = Some(40_000)`.
    db.dismiss_recitation_flag(
        &RecitationShownFlag {
            key: RecitationShownFlag::build_key("differentWord", 1, 2, 1),
            kind: "differentWord".to_owned(),
            surah: 1,
            ayah: 2,
            word: 1,
            total_words: Some(4),
        },
        26_000,
    )
    .expect("dismiss flag");

    let all_stats = db
        .get_recitation_analytics_summary(None)
        .expect("all analytics");
    assert_eq!(all_stats.total_takes, 2);
    assert_eq!(all_stats.follow_takes, 1);
    assert_eq!(all_stats.practice_takes, 1);
    assert_eq!(all_stats.identify_takes, 0);
    assert_eq!(all_stats.total_duration_ms, 15_000 + 12_000);
    assert_eq!(all_stats.total_ayat_recited, 3);
    assert_eq!(all_stats.unique_ayat_recited, 2);
    assert_eq!(all_stats.total_words_judged, 5);
    assert_eq!(all_stats.correct_words, 2);
    assert_eq!(all_stats.mistake_words, 1); // only the remaining `added: true` mistake
    assert_eq!(all_stats.corrected_words, 1);
    assert_eq!(all_stats.dismissed_words, 1);
    assert_eq!(all_stats.added_word_mistakes, 1);
    assert_eq!(all_stats.total_peeks, 1);
    assert_eq!(all_stats.total_stalls, 1);
    assert_eq!(all_stats.dismissed_flags_count, 1);
    // (2 correct + 1 corrected) / (2 + 1 + 1) = 75.0%
    assert!((all_stats.accuracy_percent - 75.0).abs() < 0.01);

    let recent_stats = db
        .get_recitation_analytics_summary(Some(40_000))
        .expect("recent analytics");
    assert_eq!(recent_stats.total_takes, 1);
    assert_eq!(recent_stats.practice_takes, 1);
    assert_eq!(recent_stats.correct_words, 1);
    assert_eq!(recent_stats.mistake_words, 0);
    assert!((recent_stats.accuracy_percent - 100.0).abs() < 0.01);

    // Now dismiss the `added: true` mark too -> zero remaining open mistakes!
    assert!(
        db.dismiss_recitation_word("take-v4-1", 1, 2, 2, true)
            .expect("dismiss added=true")
    );
    assert!(
        db.list_recitation_mistakes(false, None)
            .expect("no open mistakes")
            .is_empty()
    );
}
