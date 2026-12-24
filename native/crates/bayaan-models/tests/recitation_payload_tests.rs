// @ai-generated
use bayaan_models::{RecitationMistakeKind, RecitationTakeRecord};

const RN_TAKE: &str = r#"{
    "id":"t1","purpose":"follow","startedAt":1750000000000,"endedAt":1750000060000,
    "hidden":true,"expected":{"surah":1,"ayah":1,"ayahEnd":7},"stopReason":"user",
    "ayat":[{"surah":1,"ayah":1,"confidence":null}],
    "flags":[{"kind":"skippedWord","surah":1,"ayah":1,"word":2,"source":"word"}],
    "peeks":[{"surah":1,"ayah":1,"kind":"word","at":1750000001000}],
    "stalls":[{"surah":1,"ayah":1,"wordIndex":2,"ms":3500,"at":1750000005000}],
    "words":[
        {"surah":1,"ayah":1,"word":2,"result":"mistake","kind":"added","hidden":true,"at":1750000002000},
        {"surah":1,"ayah":1,"word":2,"result":"correct","kind":null,"hidden":true,"at":1750000003000}
    ]
}"#;

#[test]
fn react_native_take_payload_decodes_and_round_trips_as_native() -> Result<(), serde_json::Error> {
    let take: RecitationTakeRecord = serde_json::from_str(RN_TAKE)?;

    assert_eq!(take.started_at_ms, 1_750_000_000_000);
    assert_eq!(take.ended_at_ms, 1_750_000_060_000);
    assert_eq!(take.stop_reason, "user");
    assert_eq!(
        take.expected_json.as_deref(),
        Some(r#"{"surah":1,"ayah":1,"ayahEnd":7}"#)
    );
    assert_eq!(take.flags.len(), 1);
    assert_eq!(take.peeks[0].at_ms, 1_750_000_001_000);
    assert_eq!(take.stalls[0].word_index, 2);
    assert_eq!(take.stalls[0].duration_ms, 3500);
    assert_eq!(take.stalls[0].at_ms, 1_750_000_005_000);

    let [added, own] = take.words.as_slice() else {
        panic!("expected two words, got {:?}", take.words);
    };
    assert_eq!(added.take_id, "t1");
    assert_eq!(added.kind, Some(RecitationMistakeKind::Added));
    assert_eq!(added.at_ms, 1_750_000_002_000);
    assert!(added.added);
    assert_eq!(own.take_id, "t1");
    assert!(!own.added);

    let native: RecitationTakeRecord = serde_json::from_str(&serde_json::to_string(&take)?)?;
    assert_eq!(native, take);
    Ok(())
}

#[test]
fn react_native_take_without_words_or_passage_decodes() -> Result<(), serde_json::Error> {
    let take: RecitationTakeRecord = serde_json::from_str(
        r#"{"id":"t0","purpose":"identify","startedAt":1,"endedAt":2,"hidden":false,
            "expected":null,"stopReason":"not_found","ayat":[],"flags":[],"peeks":[],"stalls":[]}"#,
    )?;
    assert!(take.words.is_empty());
    assert_eq!(take.expected_json, None);
    Ok(())
}
