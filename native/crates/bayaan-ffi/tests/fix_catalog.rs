// @ai-generated
//! Regression tests for how the engine uses the reciter catalogue.

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAppSettingsPatch, FfiLocalTimeContext, FfiMemoryTier,
};
use bayaan_models::LanguageCode;
use serde_json::{Value, json};

type TestResult = Result<(), Box<dyn std::error::Error>>;

const MISHARY: &str = "b3bca7d8-b004-4511-b46e-f3527f6b1f67";

fn reciter(id: &str, name: &str, rewayat: &[(&str, &str, &[u16])]) -> Value {
    let streams: Vec<Value> = rewayat
        .iter()
        .map(|(id, name, surahs)| {
            json!({
                "id": id, "name": name, "style": "murattal",
                "server": format!("https://audio.example/{id}"),
                "surah_total": surahs.len(), "surah_list": surahs,
            })
        })
        .collect();
    json!({"id": id, "name": name, "rewayat": streams})
}

fn engine_with(
    reciters: &[Value],
) -> Result<std::sync::Arc<BayaanEngine>, Box<dyn std::error::Error>> {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(json!(reciters).to_string())?;
    Ok(engine)
}

fn friday() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: "2026-12-11".to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

/// The widget players take a reciter's first rewayah, so a default the user did not pick must not
/// reach them while its first rewayah has only a few surahs, as Mishary Alafasi's has.
#[test]
fn widgets_name_no_default_reciter_until_the_user_picks() -> TestResult {
    let all: Vec<u16> = (1..=114).collect();
    let engine = engine_with(&[
        reciter("a", "A Reciter", &[("h", "Hafs A'n Assem", &all)]),
        reciter(
            MISHARY,
            "Mishary Alafasi",
            &[
                ("d", "AlDorai A'n Al-Kisa'ai", &[12, 14, 25, 87, 97, 99]),
                ("m", "Hafs A'n Assem", &all),
            ],
        ),
    ])?;
    let default_reciter = || -> Result<Value, Box<dyn std::error::Error>> {
        let snapshot: Value =
            serde_json::from_str(&engine.build_widget_snapshot(friday())?.snapshot_json)?;
        Ok(snapshot["defaultReciter"]["id"].clone())
    };
    assert_eq!(default_reciter()?, Value::Null);
    engine.update_app_settings(FfiAppSettingsPatch {
        set_default_reciter: true,
        default_reciter_id: Some("a".to_owned()),
        ..Default::default()
    })?;
    assert_eq!(default_reciter()?, "a");
    Ok(())
}

#[test]
fn spotlight_widget_rotates_through_the_curated_order() -> TestResult {
    let hafs: &[(&str, &str, &[u16])] = &[("h", "Hafs A'n Assem", &[1])];
    let engine = engine_with(&[
        reciter("trending", "Yasser Al-Dosari", hafs),
        reciter("other", "Someone Else", hafs),
        reciter("original", "Hazem Hassan", hafs),
        reciter("featured-2", "Ahmad Alhuthaifi", hafs),
        reciter("featured-1", "Bandar Balilah", hafs),
    ])?;
    let content: Value =
        serde_json::from_str(&engine.build_widget_snapshot(friday())?.content_json)?;
    let ids: Vec<&str> = content["spotlight"]
        .as_array()
        .ok_or("no spotlight")?
        .iter()
        .filter_map(|r| r["id"].as_str())
        .collect();
    assert_eq!(ids, ["featured-1", "featured-2", "original", "trending"]);
    Ok(())
}

#[test]
fn a_track_without_a_rewayah_streams_and_downloads_the_same_file() -> TestResult {
    let engine = engine_with(&[reciter(
        "a",
        "A Reciter",
        &[
            ("w", "Warsh A'n Nafi'", &[1]),
            ("h", "Hafs A'n Assem", &[1, 2]),
        ],
    )])?;
    for (surah, url) in [
        (1, "https://audio.example/w/001.mp3"),
        (2, "https://audio.example/h/002.mp3"),
    ] {
        for rewayah in [None, Some(String::new())] {
            assert_eq!(
                engine.build_surah_audio_url("a".into(), rewayah.clone(), surah)?,
                url
            );
            let plan = engine.download_plan_surah("a".into(), rewayah, surah, "/docs".into())?;
            assert_eq!(plan.specs[0].url, url);
        }
    }
    Ok(())
}

#[test]
fn a_cached_catalogue_replaces_the_bundled_one_at_startup() -> TestResult {
    let hafs: &[(&str, &str, &[u16])] = &[("h", "Hafs A'n Assem", &[1])];
    let dir = std::env::temp_dir().join(format!("bayaan-fix-catalog-{}", std::process::id()));
    let data = dir.join("data");
    std::fs::create_dir_all(&data)?;
    std::fs::write(
        data.join("reciters-fallback.json"),
        json!([reciter("bundled", "Bundled", hafs)]).to_string(),
    )?;
    let ids_with_cache = |cache: &str| -> Result<Vec<String>, Box<dyn std::error::Error>> {
        std::fs::write(data.join("reciters_cache.json"), cache)?;
        let engine = BayaanEngine::open_assets_dir(
            dir.to_string_lossy().into_owned(),
            None,
            LanguageCode::En,
            FfiMemoryTier::Standard4Gb,
        )?;
        let reciters = engine.search_reciters(None, None, None, false)?;
        Ok(reciters.into_iter().map(|r| r.id).collect())
    };
    let live = json!({"data": [reciter("live", "Live", hafs)]}).to_string();
    let with_live = ids_with_cache(&live);
    let with_garbage = ids_with_cache("not json");
    std::fs::remove_dir_all(&dir)?;
    assert_eq!(with_live?, ["live"]);
    assert_eq!(with_garbage?, ["bundled"]);
    Ok(())
}
