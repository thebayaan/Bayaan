// @ai-generated
//! The reciter, the spotlight and the ayah of the day.

use super::*;

fn widget_default_reciter(engine: &BayaanEngine) -> Result<Option<String>, Box<dyn Error>> {
    Ok(widget_bundle(engine)?
        .snapshot
        .default_reciter
        .map(|r| r.id))
}

#[test]
fn widgets_and_car_suggest_the_built_in_reciter_until_the_user_picks_one() -> TestResult {
    let warsh = reciter_json("warsh", "Abdelaziz Sheim", "Warsh A'n Nafi'");
    let hafs = reciter_json("hafs", "Bandar Balilah", "Hafs A'n Assem");
    let mishary = reciter_json(MISHARY_ID, "Mishary Alafasi", "Hafs A'n Assem");
    let engine = engine_with_reciters(&[warsh.clone(), hafs.clone(), mishary])?;

    let bundle = widget_bundle(&engine)?;
    let default_reciter = bundle
        .snapshot
        .default_reciter
        .ok_or("expected a default reciter")?;
    assert_eq!(default_reciter.id, MISHARY_ID);
    let suggestions: Vec<(u16, &str)> = bundle
        .snapshot
        .up_next
        .iter()
        .map(|t| (t.surah_id, t.reciter_id.as_str()))
        .collect();
    assert_eq!(
        suggestions,
        [(bundle.situational.surah_of_the_day, MISHARY_ID)],
        "a new user gets the surah of the day"
    );
    assert!(matches!(
        &bundle.situational.default_pinned_reciter,
        FfiPinnedReciterWidgetState::Ready { id, .. } if id == MISHARY_ID
    ));
    assert_eq!(
        car_snapshot(&engine)?.top_reciter_id.as_deref(),
        Some(MISHARY_ID)
    );
    assert_eq!(
        engine.get_app_settings()?.default_reciter_id,
        None,
        "the fallback is not a pick"
    );

    // A pick wins while the catalog has it.
    pick_default_reciter(&engine, "warsh")?;
    assert_eq!(widget_default_reciter(&engine)?.as_deref(), Some("warsh"));
    assert_eq!(
        car_snapshot(&engine)?.top_reciter_id.as_deref(),
        Some("warsh")
    );
    pick_default_reciter(&engine, "no-longer-listed")?;
    assert_eq!(
        widget_default_reciter(&engine)?.as_deref(),
        Some(MISHARY_ID)
    );

    // Without the built-in reciter: any Hafs reciter, then the first one, then none.
    let no_mishary = engine_with_reciters(&[warsh.clone(), hafs])?;
    assert_eq!(
        widget_default_reciter(&no_mishary)?.as_deref(),
        Some("hafs")
    );
    let only_warsh = engine_with_reciters(&[warsh])?;
    assert_eq!(
        widget_default_reciter(&only_warsh)?.as_deref(),
        Some("warsh")
    );
    let no_catalog = BayaanEngine::in_memory()?;
    assert_eq!(widget_default_reciter(&no_catalog)?, None);
    Ok(())
}

// ── Reciter Spotlight (`syncContentWidgets.ts` spotlightReciters) ───────────

#[test]
fn the_spotlight_rotates_through_featured_originals_and_trending_in_rn_order() -> TestResult {
    let names = [
        "Yasser Al-Dosari",       // Trending
        "Hazem Hassan",           // Bayaan Originals
        "Mahmoud Ali Albanna",    // in none of them
        "Albaraa Basfar",         // Featured and Bayaan Originals
        "Bandar Balilah",         // Featured
        "Ahmad Talib bin Humaid", // Featured and Trending
    ];
    let reciters: Vec<String> = names
        .iter()
        .map(|name| reciter_json(&name.replace(' ', "-"), name, "Hafs A'n Assem"))
        .collect();
    let engine = engine_with_reciters(&reciters)?;

    let bundle = widget_bundle(&engine)?;
    let spotlight: Vec<&str> = bundle
        .content
        .spotlight
        .iter()
        .map(|r| r.name.as_str())
        .collect();
    assert_eq!(
        spotlight,
        [
            "Bandar Balilah",
            "Ahmad Talib bin Humaid",
            "Albaraa Basfar",
            "Hazem Hassan",
            "Yasser Al-Dosari",
        ]
    );

    // A fork's own catalog names none of them, so every reciter takes a turn, in catalog order.
    let fork = engine_with_reciters(&[
        reciter_json("b", "Reciter B", "Hafs A'n Assem"),
        reciter_json("a", "Reciter A", "Hafs A'n Assem"),
    ])?;
    let everyone: Vec<String> = widget_bundle(&fork)?
        .content
        .spotlight
        .into_iter()
        .map(|r| r.id)
        .collect();
    assert_eq!(everyone, ["b", "a"]);
    Ok(())
}

// ── Ayah of the Day (`ayat.json`, `WidgetLogic.ayahIndex`) ──────────────────

#[test]
fn the_ayah_of_the_day_rotates_through_all_390_verses() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let ayah_on = |ymd: &str| -> Result<(String, String), Box<dyn Error>> {
        let bundle = engine
            .build_widget_snapshot(local_time(ymd))?
            .bundle
            .ok_or("expected a widget bundle")?;
        let shown = bundle
            .situational
            .ayah_of_the_day
            .ok_or("expected an ayah of the day")?;
        Ok((shown.ayah.key, shown.ayah.arabic))
    };

    // `WidgetLogicTest.kt` pins 2024-02-29 to index 282 of 390.
    assert_eq!(ayah_on("2024-02-29")?.0, "54:54");

    let day_ms = 86_400_000;
    let mut keys = BTreeSet::new();
    for day in 0..390 {
        let ymd = LocalTimeContext::from_unix_ms_with_offset(1_797_426_000_000 + day * day_ms, 0)
            .date_ymd();
        let (key, arabic) = ayah_on(&ymd)?;
        assert!(
            arabic
                .split(' ')
                .next_back()
                .is_some_and(|word| word.starts_with('\u{06DD}')),
            "{key} is cut off: {arabic}"
        );
        keys.insert(key);
    }
    assert_eq!(keys.len(), 390);
    Ok(())
}

// ── Recitation settings carried over from RN (`mushafSettingsStore.ts`) ─────

#[test]
fn the_upgrade_keeps_mistake_checking_and_its_haptics_off() -> TestResult {
    let sandbox = TempDir::new("recitation_settings")?;
    let engine = BayaanEngine::in_memory()?;
    // The import stores each `mushaf-settings` field as a `mushaf.<field>` preference.
    for key in [
        "mushaf.recitationCheckMistakes",
        "mushaf.recitationMistakeHaptics",
    ] {
        engine.set_preference(key.to_owned(), "false".to_owned(), 1_797_000_000_000)?;
    }
    let path = |relative: &str| sandbox.join(relative).to_string_lossy().into_owned();
    let _ = engine.migrate_ios_rn_v2(
        FfiIosMigrationPaths {
            documents_dir: path("Documents"),
            sqlite_dir: path("Documents/SQLite"),
            async_storage_dir: path("AsyncStorage"),
            app_group_dir: path("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        },
        None,
    )?;

    let settings = engine.get_app_settings()?;
    assert!(!settings.recitation_check_mistakes);
    assert!(!settings.recitation_mistake_haptics);
    Ok(())
}

#[test]
fn a_surah_asked_for_without_a_rewayah_plays_a_recording_that_has_it() -> TestResult {
    let stream = |id: &str, name: &str, surahs: &str| {
        format!(
            r#"{{"id":"{id}","name":"{name}","style":"murattal","server":"https://cdn.example/{id}","surah_list":[{surahs}]}}"#
        )
    };
    let all: Vec<String> = (1..=114).map(|surah| surah.to_string()).collect();
    let mishary = format!(
        r#"{{"id":"{MISHARY_ID}","name":"Mishary Alafasi","rewayat":[{},{}]}}"#,
        stream("ad-dorai", "AlDorai A'n Al-Kisa'ai", "12,14,87"),
        stream("hafs", "Hafs A'n Assem", &all.join(",")),
    );
    let other = format!(
        r#"{{"id":"other","name":"Bandar Balilah","rewayat":[{}]}}"#,
        stream("other-hafs", "Hafs A'n Assem", "1,2,3"),
    );
    let engine = engine_with_reciters(&[other, mishary])?;
    let default_id = || -> Result<Option<String>, Box<dyn Error>> {
        Ok(engine.get_default_reciter()?.map(|r| r.id))
    };

    // Nobody has picked a reciter: Mishary Alafasi, in the recording that has Al-Kahf.
    assert_eq!(default_id()?.as_deref(), Some(MISHARY_ID));
    let from_list = |surah, preferred: Option<&str>| {
        engine.default_reciter_rewayat_id_for_surah(surah, preferred.map(str::to_owned))
    };
    assert_eq!(from_list(18, None)?.as_deref(), Some("hafs"));
    assert_eq!(
        from_list(12, Some("ad-dorai"))?.as_deref(),
        Some("ad-dorai")
    );
    assert_eq!(from_list(18, Some("ad-dorai"))?.as_deref(), Some("hafs"));

    let from_widget = |surah, reciter: Option<&str>, has_ayah| {
        engine.widget_rewayat_id_for_surah(surah, reciter.map(str::to_owned), has_ayah)
    };
    assert_eq!(from_widget(12, None, false)?.as_deref(), Some("hafs"));
    assert_eq!(
        from_widget(12, Some(MISHARY_ID), true)?.as_deref(),
        Some("hafs")
    );
    assert_eq!(from_widget(18, Some("other"), false)?, None);
    assert_eq!(from_widget(18, Some("nobody"), false)?, None);

    // A picked reciter who has not recorded the surah: the caller opens the reciter list.
    pick_default_reciter(&engine, "other")?;
    assert_eq!(default_id()?.as_deref(), Some("other"));
    assert_eq!(from_list(18, None)?, None);
    Ok(())
}
