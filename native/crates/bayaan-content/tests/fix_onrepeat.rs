// @ai-generated
//! The car Home's "On repeat" section, ported from
//! `services/car/snapshot/__tests__/buildCarSnapshot.test.ts`.

use std::error::Error;

use bayaan_content::widget_car_planner::{
    CarItemAction, CarPlayRequest, CarSectionStyle, CarSnapshotInput, PlannerReciterInput,
    PlannerRewayahInput, PlannerSurahPlayCount, PlannerTrackInput, build_car_snapshot,
};
use bayaan_models::LocalTimeContext;

#[test]
fn builds_on_repeat_from_play_counts_with_the_reciter_last_played() -> Result<(), Box<dyn Error>> {
    let sudais = PlannerReciterInput {
        id: "r2".to_owned(),
        name: "Sudais".to_owned(),
        image_url: None,
        is_favorite: false,
        is_spotlight_candidate: false,
        rewayat: vec![PlannerRewayahInput {
            id: "r2-hafs".to_owned(),
            name: "Hafs".to_owned(),
            style: "murattal".to_owned(),
            surah_ids: Vec::new(),
        }],
    };
    let recent = PlannerTrackInput {
        surah_id: 18,
        surah_name: None,
        reciter_id: "r2".to_owned(),
        reciter_name: "Sudais".to_owned(),
        rewayat_id: Some("r2-hafs".to_owned()),
        is_user_upload: false,
        user_recitation_id: None,
        progress: 0.5,
        duration_sec: 100.0,
        timestamp_ms: 1,
    };
    let count = |surah_id, days, last_played_ms| PlannerSurahPlayCount {
        surah_id,
        days,
        last_played_ms,
    };
    let snap = build_car_snapshot(
        &CarSnapshotInput {
            reciters: vec![sudais],
            recent_tracks: vec![recent],
            play_counts: vec![count(1, 1, 5), count(2, 3, 1), count(18, 3, 9)],
            ..CarSnapshotInput::default()
        },
        &LocalTimeContext {
            year: 2026,
            month: 10,
            day: 9,
            weekday: 6,
            hour: 12,
            minute: 0,
            tz_offset_seconds: 0,
        },
    )?;

    let section = snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "on-repeat")
        .ok_or("no on-repeat section")?;
    assert_eq!(section.title, "On repeat");
    assert_eq!(section.style, CarSectionStyle::Cards);
    let items: Vec<_> = section
        .items
        .iter()
        .map(|item| {
            let request = match &item.action {
                CarItemAction::Play {
                    request:
                        CarPlayRequest::Surah {
                            reciter_id,
                            rewayat_id,
                            surah_id,
                            ..
                        },
                } => Some((reciter_id.as_str(), rewayat_id.as_str(), *surah_id)),
                _ => None,
            };
            (item.id.as_str(), item.subtitle.as_deref(), request)
        })
        .collect();
    assert_eq!(
        items,
        [
            ("repeat:18", Some("Sudais"), Some(("r2", "r2-hafs", 18))),
            ("repeat:2", Some("Sudais"), Some(("r2", "r2-hafs", 2))),
        ]
    );
    Ok(())
}
