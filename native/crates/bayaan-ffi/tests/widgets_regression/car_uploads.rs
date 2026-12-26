// @ai-generated
//! Uploads in the car.

use super::*;

// ── Uploads in the car (`services/car/snapshot/uploads.ts`) ─────────────────

fn upload(id: &str, created_at_ms: i64) -> FfiUserUpload {
    FfiUserUpload {
        id: id.to_owned(),
        local_path: format!("{id}.m4a"),
        original_filename: format!("{id}.m4a"),
        title: None,
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: Some(60_000),
        upload_type: None,
        category: None,
        rewayah: Some("hafs".to_owned()),
        style: None,
        recording_type: None,
        is_personal: true,
        created_at_ms,
        updated_at_ms: created_at_ms,
    }
}

type CarRow = (String, String, Option<u16>);

/// `(title, subtitle, surah card)` of every row in the car's Uploads list.
fn car_upload_rows(car: &FfiCarSnapshot) -> Result<Vec<CarRow>, Box<dyn Error>> {
    let list = car
        .lists
        .iter()
        .find(|l| l.id == "uploads")
        .ok_or("expected an uploads list")?;
    list.items
        .iter()
        .map(|item| {
            let surah = match &item.artwork {
                FfiCarArtwork::Surah { surah_id } => Some(*surah_id),
                FfiCarArtwork::Icon {
                    name: FfiCarIconName::Uploads,
                    ..
                } => None,
                other => return Err(format!("unexpected artwork {other:?}").into()),
            };
            Ok((
                item.title.clone(),
                item.subtitle.clone().unwrap_or_default(),
                surah,
            ))
        })
        .collect()
}

fn car_row(title: &str, subtitle: &str, surah: Option<u16>) -> CarRow {
    (title.to_owned(), subtitle.to_owned(), surah)
}

#[test]
fn car_uploads_are_named_after_their_surah_and_reciter() -> TestResult {
    let engine = engine_with_reciters(&[reciter_json(
        MISHARY_ID,
        "Mishary Alafasi",
        "Hafs A'n Assem",
    )])?;
    engine.upsert_custom_reciter(FfiCustomReciter {
        id: "c1".to_owned(),
        name: "Dad".to_owned(),
        image_uri: None,
        created_at_ms: 1,
    })?;
    let uploads = [
        FfiUserUpload {
            original_filename: "AUD-20250318-WA0004.m4a".to_owned(),
            upload_type: Some(FfiUserUploadType::Surah),
            surah_number: Some(18),
            reciter_id: Some(MISHARY_ID.to_owned()),
            ..upload("a", 6_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Other),
            title: Some("Dua Qunoot".to_owned()),
            custom_reciter_id: Some("c1".to_owned()),
            ..upload("b", 5_000)
        },
        FfiUserUpload {
            title: Some("Imported title".to_owned()),
            original_filename: "voice.memo.m4a".to_owned(),
            ..upload("c", 4_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Other),
            ..upload("d", 3_000)
        },
        FfiUserUpload {
            upload_type: Some(FfiUserUploadType::Surah),
            surah_number: Some(2),
            reciter_id: Some("unknown".to_owned()),
            ..upload("e", 2_000)
        },
    ];
    for row in &uploads {
        engine.upsert_user_upload(row.clone())?;
    }

    assert_eq!(
        car_upload_rows(&car_snapshot(&engine)?)?,
        [
            car_row("Al-Kahf", "Mishary Alafasi", Some(18)),
            car_row("Dua Qunoot", "Dad", None),
            car_row("voice.memo", "Untagged", None),
            car_row("d", "d", None),
            car_row("Al-Baqarah", "e", Some(2)),
        ]
    );
    Ok(())
}

#[test]
fn car_uploads_that_would_look_the_same_show_their_date() -> TestResult {
    let engine = engine_with_reciters(&[reciter_json(
        MISHARY_ID,
        "Mishary Alafasi",
        "Hafs A'n Assem",
    )])?;
    let hud = |id: &str, created_at_ms: i64| FfiUserUpload {
        upload_type: Some(FfiUserUploadType::Surah),
        surah_number: Some(11),
        reciter_id: Some(MISHARY_ID.to_owned()),
        ..upload(id, created_at_ms)
    };
    // 2025-04-02 22:30 UTC and 2025-03-18 07:27 UTC.
    engine.upsert_user_upload(hud("april", 1_743_633_000_000))?;
    engine.upsert_user_upload(hud("march", 1_742_282_820_000))?;
    engine.upsert_user_upload(FfiUserUpload {
        upload_type: Some(FfiUserUploadType::Other),
        title: Some("Qunoot".to_owned()),
        reciter_id: Some(MISHARY_ID.to_owned()),
        ..upload("qunoot", 1_742_000_000_000)
    })?;
    engine.record_listening_history(
        FfiListeningHistoryEntry {
            id: "recent".to_owned(),
            reciter_id: MISHARY_ID.to_owned(),
            rewayat_id: None,
            surah_number: Some(11),
            position_ms: 1_000,
            duration_ms: 60_000,
            is_user_upload: true,
            user_recitation_id: Some("march".to_owned()),
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 1_797_000_000_000,
        },
        true,
    )?;

    let time = FfiLocalTimeContext {
        tz_offset_minutes: 180, // Makkah, where the first upload is already on 3 April
        ..local_time("2026-12-11")
    };
    let car = engine.car_build_snapshot(time)?;
    assert_eq!(
        car_upload_rows(&car)?,
        [
            car_row("Hud", "Mishary Alafasi · Apr 3, 2025", Some(11)),
            car_row("Hud", "Mishary Alafasi · Mar 18, 2025", Some(11)),
            car_row("Qunoot", "Mishary Alafasi", None),
        ]
    );

    // RN adds the date in the Uploads list only.
    let recent = car
        .home_sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .and_then(|s| s.items.first())
        .ok_or("expected a recent upload")?;
    assert_eq!(recent.title, "Hud");
    assert_eq!(recent.subtitle.as_deref(), Some("Mishary Alafasi"));
    Ok(())
}
