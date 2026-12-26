// @ai-generated
//! "On repeat" through the exported calls: the players' listening record and the car snapshot.

use bayaan_ffi::{BayaanEngine, BayaanEngineConfig, FfiLocalTimeContext};
use bayaan_models::BayaanError;

const MINUTE: u64 = 60_000;

fn on_day(ymd: &str) -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_796_990_400_000, // 2026-12-11T12:00:00Z
        local_ymd: ymd.to_owned(),
        local_hour: 12,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

fn on_repeat(engine: &BayaanEngine) -> Result<Vec<String>, BayaanError> {
    Ok(engine
        .car_build_snapshot(on_day("2026-12-11"))?
        .home_sections
        .into_iter()
        .filter(|s| s.id == "on-repeat")
        .flat_map(|s| s.items)
        .map(|i| i.id)
        .collect())
}

#[test]
fn surahs_heard_on_two_of_the_last_30_days_are_on_repeat() -> Result<(), BayaanError> {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(
        r#"[{"id":"rec-1","name":"Reciter","slug":"reciter","image_url":null,"rewayat":[{"id":"rw-1","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/1/","surah_total":114}]}]"#
            .to_owned(),
    )?;
    engine.analytics_set_consent(false)?;
    assert!(on_repeat(&engine)?.is_empty());

    let record = |surah, ms, ymd| engine.analytics_record_surah_listening(surah, ms, on_day(ymd));
    // Surah 67: a minute on each of two days, the first in two parts.
    record(67, 20_000, "2026-12-10")?;
    record(67, 40_000, "2026-12-10")?;
    record(67, MINUTE, "2026-12-11")?;
    // Under a minute on one of its days.
    record(2, MINUTE - 1, "2026-12-10")?;
    record(2, MINUTE, "2026-12-11")?;
    // The window starts on 2026-11-12.
    record(36, MINUTE, "2026-11-11")?;
    record(36, MINUTE, "2026-12-11")?;
    record(18, MINUTE, "2026-11-12")?;
    record(18, MINUTE, "2026-12-09")?;
    // One day from the upgrade import and one recorded here.
    engine.set_preference(
        "analytics:daily:2026-12-01".to_owned(),
        r#"{"date":"2026-12-01","surahs":{"55":120000}}"#.to_owned(),
        1,
    )?;
    record(55, MINUTE, "2026-12-02")?;

    // Two days each, so the most recent comes first.
    let expected = ["repeat:67", "repeat:18", "repeat:55"];
    assert_eq!(on_repeat(&engine)?, expected);
    assert_eq!(on_repeat(&engine)?, expected);

    assert!(record(0, MINUTE, "2026-12-11").is_err());
    assert!(record(1, MINUTE, "2026-13-01").is_err());
    Ok(())
}
