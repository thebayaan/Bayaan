// @ai-generated
//! What the widgets show as playing.

use super::*;

// ── Now playing: always the main player (`collectSnapshotInput.ts`) ─────────

/// Plays Ya-Sin, the second of three surahs, at 1.25x up to 2:05 of 20:00.
fn play_main_queue(engine: &BayaanEngine) -> TestResult {
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![
            track("s18", AudioSourceKind::Main, "Al-Kahf", Some(18)),
            track("s36", AudioSourceKind::Main, "Ya-Sin", Some(36)),
            track("s67", AudioSourceKind::Main, "Al-Mulk", Some(67)),
        ],
        1,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Main, 1_200_000)?;
    let _ = engine.audio_dispatch(PlayerCommand::SetRate { rate: 1.25 })?;
    let _ = engine.audio_sync_position_ms(AudioSourceKind::Main, 125_000)?;
    Ok(())
}

fn assert_now_playing_is_ya_sin(engine: &BayaanEngine, playing: bool, when: &str) -> TestResult {
    let bundle = widget_bundle(engine)?;
    let np = bundle
        .snapshot
        .now_playing
        .as_ref()
        .ok_or_else(|| format!("{when}: expected a now-playing track"))?;
    assert_eq!(np.track.surah_id, 36, "{when}: track");
    assert_eq!(np.is_playing, playing, "{when}: is_playing");
    assert!((np.position_sec - 125.0).abs() < 1e-9, "{when}: position");
    assert!((np.duration_sec - 1_200.0).abs() < 1e-9, "{when}: duration");
    assert!((np.rate - 1.25).abs() < 1e-6, "{when}: rate");
    let up_next: Vec<u16> = bundle.snapshot.up_next.iter().map(|t| t.surah_id).collect();
    assert_eq!(up_next, [67], "{when}: up next");

    assert_eq!(
        bundle.controls.playback_control.is_playing, playing,
        "{when}: Control Center toggle"
    );
    let activity = bundle
        .live_activities
        .now_playing
        .as_ref()
        .ok_or_else(|| format!("{when}: expected a now-playing activity"))?;
    assert_eq!(activity.surah_id, 36, "{when}: Live Activity track");
    assert_eq!(activity.is_playing, playing, "{when}: Live Activity state");
    Ok(())
}

#[test]
fn now_playing_stays_on_the_paused_main_track_while_the_mushaf_plays() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    play_main_queue(&engine)?;
    assert_now_playing_is_ya_sin(&engine, true, "main queue playing")?;

    let _ = engine.mushaf_player_start(FfiMushafPlaybackRequest {
        rewayat_id: "hafs-1".to_owned(),
        reciter_name: "Mahmoud Khalil Al-Hussary".to_owned(),
        server_url: "https://cdn.example/hafs-1".to_owned(),
        surah: 112,
        start_ayah: 1,
        range_start_surah: None,
        range_start_ayah: None,
        range_end_surah: None,
        range_end_ayah: None,
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
        mushaf_rewayah: Some(RewayahId::Hafs),
        reciter_id: None,
        // @ai-start
        start_unit: None,
        range_start_unit: None,
        range_end_unit: None,
        // @ai-end
    })?;
    let timings: Vec<String> = (1..=4u64)
        .map(|ayah| {
            format!(
                r#"{{"surah_number":112,"ayah_number":{ayah},"timestamp_from":{},"timestamp_to":{},"duration":4000}}"#,
                (ayah - 1) * 4_000,
                ayah * 4_000
            )
        })
        .collect();
    let _ = engine.mushaf_player_provide_timestamps_json(
        "hafs-1".to_owned(),
        112,
        format!("[{}]", timings.join(",")),
    )?;
    let mushaf = engine.mushaf_player_tick(9_000)?;
    assert_eq!(mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert_eq!(mushaf.playback_state.status, PlaybackStatus::Playing);

    assert_now_playing_is_ya_sin(&engine, false, "Mushaf playing")
}

#[test]
fn now_playing_stays_on_the_paused_main_track_while_adhkar_plays() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    play_main_queue(&engine)?;

    let items = (1..=5)
        .map(|n| FfiAdhkarItemSpec {
            track: track(
                &format!("adhkar:{n}"),
                AudioSourceKind::Adhkar,
                "Morning Adhkar",
                None,
            ),
            repeat_count: 1,
        })
        .collect();
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        items,
        4,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;

    assert_now_playing_is_ya_sin(&engine, false, "adhkar playing")?;
    assert!(
        widget_bundle(&engine)?
            .snapshot
            .adhkar
            .is_some_and(|a| a.is_playing)
    );
    Ok(())
}

#[test]
fn a_dhikr_is_never_the_now_playing_track() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        vec![FfiAdhkarItemSpec {
            track: track("adhkar:75", AudioSourceKind::Adhkar, "Morning Adhkar", None),
            repeat_count: 1,
        }],
        0,
        true,
    )?;
    // Reciting pauses the dhikr, which stays loaded once the microphone closes.
    let _ = engine.set_mic_active(true)?;
    let _ = engine.set_mic_active(false)?;

    let bundle = widget_bundle(&engine)?;
    assert!(bundle.snapshot.now_playing.is_none());
    assert!(bundle.live_activities.now_playing.is_none());
    Ok(())
}

#[test]
fn an_upload_tagged_with_a_surah_stays_an_upload_in_the_widget_queue() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![
            track("upload-6f1c", AudioSourceKind::Main, "Dad's Kahf", Some(18)),
            track(
                "upload:7a2d",
                AudioSourceKind::Main,
                "Grandpa's Mulk",
                Some(67),
            ),
            track("s36", AudioSourceKind::Main, "Ya-Sin", Some(36)),
        ],
        0,
        true,
    )?;

    let snapshot = widget_bundle(&engine)?.snapshot;
    let now = snapshot.now_playing.ok_or("expected a now-playing track")?;
    assert!(now.track.is_user_upload);
    assert_eq!(now.track.surah_name, "Dad's Kahf");
    let up_next: Vec<(&str, bool)> = snapshot
        .up_next
        .iter()
        .map(|t| (t.surah_name.as_str(), t.is_user_upload))
        .collect();
    assert_eq!(up_next, [("Grandpa's Mulk", true), ("Ya-Sin", false)]);
    Ok(())
}

// ── Adhkar Live Activity (`planAdhkarActivity.ts`) ──────────────────────────

#[test]
fn the_adhkar_live_activity_previews_the_dhikr_text() -> TestResult {
    let dhikr = "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ وَالْحَمْدُ لِلَّهِ لَا إِلَهَ إِلَّا اللَّهُ";
    let preview: String = dhikr.chars().take(60).collect();
    assert_ne!(preview, dhikr);

    // Both apps' readers put the list name in the title and the dhikr in the subtitle. The Android
    // widget command puts them the other way round.
    for (title, subtitle) in [("Morning Adhkar", dhikr), (dhikr, "Morning Adhkar")] {
        let engine = BayaanEngine::in_memory()?;
        let mut item = track("adhkar:77", AudioSourceKind::Adhkar, title, None);
        item.subtitle = subtitle.to_owned();
        let _ = engine.audio_start_adhkar_session(
            "morning-adhkar".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![FfiAdhkarItemSpec {
                track: item,
                repeat_count: 1,
            }],
            0,
            true,
        )?;

        let bundle = widget_bundle(&engine)?;
        let activity = bundle
            .live_activities
            .adhkar_session
            .ok_or("expected an adhkar activity")?;
        assert_eq!(activity.list_title, "Morning Adhkar");
        assert_eq!(activity.preview, preview);
        assert_eq!((activity.position, activity.total), (1, 1));
        let playback = bundle.snapshot.adhkar.ok_or("expected adhkar playback")?;
        assert_eq!(playback.dhikr_id, "77");
    }
    Ok(())
}

#[test]
fn a_finished_adhkar_session_leaves_the_widgets() -> TestResult {
    let start = |engine: &BayaanEngine| -> TestResult {
        let _ = engine.audio_start_adhkar_session(
            "morning-adhkar".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![FfiAdhkarItemSpec {
                track: track("adhkar:75", AudioSourceKind::Adhkar, "Morning Adhkar", None),
                repeat_count: 1,
            }],
            0,
            true,
        )?;
        let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;
        assert!(
            widget_bundle(engine)?
                .live_activities
                .adhkar_session
                .is_some()
        );
        Ok(())
    };
    let assert_gone = |engine: &BayaanEngine, when: &str| -> TestResult {
        let bundle = widget_bundle(engine)?;
        assert!(bundle.live_activities.adhkar_session.is_none(), "{when}");
        assert!(
            bundle.snapshot.adhkar.is_none_or(|a| !a.is_playing),
            "{when}"
        );
        Ok(())
    };

    let engine = BayaanEngine::in_memory()?;
    start(&engine)?;
    let _ = engine.audio_on_track_ended(AudioSourceKind::Adhkar)?;
    assert_gone(&engine, "after the last dhikr")?;

    start(&engine)?;
    let _ = engine.audio_unified_dispatch(PlayerCommand::Stop)?;
    assert_gone(&engine, "after Stop")
}

#[test]
fn a_queue_built_in_arabic_shows_the_catalogue_name_of_its_reciter() -> TestResult {
    let engine = engine_with_reciters(&[reciter_json(
        MISHARY_ID,
        "Mishary Alafasi",
        "Hafs A'n Assem",
    )])?;
    let arabic = |id: &str, surah: u16| AudioTrack {
        artist: "مشاري العفاسي".to_owned(),
        ..track(id, AudioSourceKind::Main, "يس", Some(surah))
    };
    let mut upload = arabic("upload-mine", 1);
    upload.artist = "My father".to_owned();
    let mut departed = arabic("s67", 67);
    departed.reciter_id = Some("left-the-catalogue".to_owned());
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![arabic("s36", 36), upload, departed],
        0,
        true,
    )?;

    let bundle = widget_bundle(&engine)?;
    let playing = bundle.snapshot.now_playing.ok_or("nothing is playing")?;
    assert_eq!(playing.track.reciter_name, "Mishary Alafasi");
    let next: Vec<&str> = bundle
        .snapshot
        .up_next
        .iter()
        .map(|t| t.reciter_name.as_str())
        .collect();
    assert_eq!(next, ["My father", "مشاري العفاسي"]);
    Ok(())
}
