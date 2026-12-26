// @ai-generated
//! The queue, shuffle, sleep timer and Repeat Studio.

use super::*;

#[test]
fn ffi_503_handover_queue_shuffle_repeat_sleep_carplay_and_multithreaded_mic_stress() {
    let engine = BayaanEngine::in_memory().expect("in_memory engine");

    // 1. Verify exact speed & sleep timer presets via FFI
    let speeds = engine.audio_playback_speed_presets();
    assert_eq!(speeds.options, vec![0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]);
    assert_eq!(speeds.carplay_cycle_rates, vec![0.75, 1.0, 1.25, 1.5]);
    let sleep_presets = engine.audio_sleep_timer_presets();
    assert_eq!(sleep_presets.preset_minutes, vec![5, 15, 30, 45, 60]);
    assert!(sleep_presets.supports_end_of_surah);

    // 2. Main queue operations + Fisher-Yates shuffle + CarPlay ayah label
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![
                make_track("t1", "Al-Fatihah", 1, Some("hafs")),
                make_track("t2", "Al-Baqarah", 2, Some("warsh")),
            ],
            0,
            true,
        )
        .expect("load main");
    let _ = engine
        .audio_queue_play_next(
            AudioSourceKind::Main,
            make_track("t3", "Al-Ikhlas", 112, Some("hafs")),
        )
        .expect("play next");
    let _ = engine
        .audio_queue_add(
            AudioSourceKind::Main,
            vec![make_track("t4", "An-Nas", 114, Some("hafs"))],
        )
        .expect("add queue");
    let snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("queue snapshot");
    assert_eq!(snap.tracks.len(), 4);
    assert_eq!(snap.tracks[1].id, "t3");

    let _ = engine
        .audio_queue_shuffle(AudioSourceKind::Main, 99)
        .expect("shuffle");
    let shuf_snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("shuffled snapshot");
    assert!(shuf_snap.shuffled);
    assert_eq!(shuf_snap.current_index, 0);
    assert_eq!(shuf_snap.tracks[0].id, "t1");

    let _ = engine
        .audio_queue_unshuffle(AudioSourceKind::Main)
        .expect("unshuffle");
    let _ = engine.audio_cycle_repeat_mode().expect("cycle repeat");
    let rep_snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("repeat snapshot");
    assert_eq!(rep_snap.repeat_mode, RepeatMode::All);

    // CarPlay ayah label formats artist metadata while car_mode is active
    let _ = engine.audio_set_car_mode(true).expect("car mode on");
    let t_car = engine
        .audio_set_car_ayah_label(Some("1:3".to_owned()))
        .expect("car label");
    assert!(t_car.car_mode);
    assert!(
        t_car
            .lock_screen
            .as_ref()
            .is_some_and(|m| m.artist.contains("1:3"))
    );
    let _ = engine.audio_set_car_mode(false).expect("car mode off");

    // 3. Sleep Timer UI option highlighting (`EndOfSurah` and `Minutes(30)`)
    let _ = engine
        .audio_set_sleep_timer(Some(FfiSleepTimerMode::EndOfSurah))
        .expect("sleep eos");
    assert_eq!(
        engine
            .audio_selected_sleep_timer_option()
            .expect("selected eos")
            .as_deref(),
        Some("endOfSurah")
    );
    let _ = engine
        .audio_set_sleep_timer(Some(FfiSleepTimerMode::Minutes { minutes: 30 }))
        .expect("sleep 30m");
    assert_eq!(
        engine
            .audio_selected_sleep_timer_option()
            .expect("selected 30")
            .as_deref(),
        Some("30")
    );
    let _ = engine.audio_set_sleep_timer(None).expect("cancel sleep");

    // 4. #503 Handover: Adhkar -> Mushaf (zero Main flash!) -> Mushaf load failure restores Adhkar paused!
    let t_adhkar = engine
        .audio_unified_start_adhkar_session(
            "morning".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![
                FfiAdhkarItemSpec {
                    track: AudioTrack {
                        id: "d1".to_owned(),
                        source: AudioSourceKind::Adhkar,
                        title: "Dhikr 1".to_owned(),
                        subtitle: "Morning".to_owned(),
                        artist: "Hisnul Muslim".to_owned(),
                        url: "https://cdn.thebayaan.com/adhkar/1.mp3".to_owned(),
                        local_path: None,
                        artwork_url: None,
                        reciter_id: None,
                        rewayah_id: None,
                        surah: None,
                        ayah: None,
                        duration_ms: Some(10_000),
                    },
                    repeat_count: 1,
                },
                FfiAdhkarItemSpec {
                    track: AudioTrack {
                        id: "d2".to_owned(),
                        source: AudioSourceKind::Adhkar,
                        title: "Dhikr 2".to_owned(),
                        subtitle: "Morning".to_owned(),
                        artist: "Hisnul Muslim".to_owned(),
                        url: "https://cdn.thebayaan.com/adhkar/2.mp3".to_owned(),
                        local_path: None,
                        artwork_url: None,
                        reciter_id: None,
                        rewayah_id: None,
                        surah: None,
                        ayah: None,
                        duration_ms: Some(10_000),
                    },
                    repeat_count: 1,
                },
            ],
            0,
            true,
        )
        .expect("start adhkar");
    assert_eq!(t_adhkar.active_channel, FfiAudioChannel::Adhkar);
    assert_eq!(
        t_adhkar.adhkar_track_controls.map(|c| (c.previous, c.next)),
        Some((false, true))
    );

    let t_mushaf = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-1".to_owned(),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.thebayaan.com/audio/hafs-1".to_owned(),
            surah: 112,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("alafasy".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf from adhkar");
    assert_eq!(t_mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert!(!t_mushaf.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::UpdateLockScreen { metadata, .. }
        } if metadata.title == "Al-Fatihah"
    )));

    // Mushaf load failure restores Adhkar paused cleanly!
    let t_failed = engine
        .mushaf_player_on_load_failed("offline".to_owned())
        .expect("mushaf load failed");
    assert_eq!(t_failed.active_channel, FfiAudioChannel::Adhkar);
    assert_eq!(t_failed.playback_state.status, PlaybackStatus::Paused);
    // The reader shows the exact reason itself.
    assert!(t_failed.notices.is_empty());

    // Track rewayah resolution & saved-rewayah fallback notice
    let resolved = engine.audio_resolve_track_rewayah(Some("Al-Kisa'i".to_owned()), None, true);
    assert_eq!(resolved.rewayah, RewayahId::Hafs);
    assert!(resolved.is_fallback);
    let t_fb = engine
        .audio_report_saved_rewayah_fallback(RewayahId::Qalun)
        .expect("saved fallback notice");
    assert!(
        t_fb.notices
            .iter()
            .any(|n| n.kind == FfiAudioNoticeKind::SavedRewayahFallback
                && n.rewayah == Some(RewayahId::Qalun))
    );

    // 5. Multi-threaded `set_mic_active` exclusion stress test (zero deadlocks, strict invariants!)
    let mut handles = Vec::new();
    for worker in 0..4u32 {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            for i in 0..20u32 {
                match (worker + i) % 4 {
                    0 => {
                        let t = eng.set_mic_active(true).expect("mic on");
                        assert!(t.mic_active);
                        assert_eq!(t.active_channel, FfiAudioChannel::MicActive);
                        assert_eq!(t.session_mode, FfiAudioSessionMode::MicCapture);
                        assert!(t.ambient_mixer.tracks.iter().all(|a| !a.playing));
                    }
                    1 => {
                        let _ = eng.set_mic_active(false).expect("mic off");
                    }
                    2 => {
                        let _ = eng
                            .audio_set_ambient(FfiAmbientSoundId::Rain, 0.5, i % 2 == 0)
                            .expect("ambient");
                    }
                    _ => {
                        let _ = eng
                            .audio_unified_dispatch(PlayerCommand::TogglePlayPause)
                            .expect("dispatch");
                    }
                }
            }
        }));
    }
    for h in handles {
        h.join().expect("stress thread completed cleanly");
    }
    let final_snap = engine.audio_unified_snapshot().expect("final snapshot");
    if final_snap.mic_active {
        assert_eq!(final_snap.active_channel, FfiAudioChannel::MicActive);
        assert!(final_snap.ambient_mixer.tracks.iter().all(|a| !a.playing));
    }
}

#[test]
fn ffi_repair_r2_repeat_studio_partial_vote_mic_noop_cache_invalidation_and_range_start() {
    use std::sync::atomic::AtomicUsize;

    struct CountingObserver {
        audio_events: Arc<AtomicUsize>,
    }
    impl BayaanEngineObserver for CountingObserver {
        fn on_engine_event(&self, event: FfiEngineEvent) {
            if matches!(event, FfiEngineEvent::AudioTransition { .. }) {
                self.audio_events.fetch_add(1, Ordering::SeqCst);
            }
        }
    }

    let dir = TempDir::new("repair_r2_regressions");
    let user_db_path = dir.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");

    let audio_events = Arc::new(AtomicUsize::new(0));
    engine
        .set_observer(Box::new(CountingObserver {
            audio_events: Arc::clone(&audio_events),
        }))
        .expect("set observer");

    // 1. MINOR-4: set_mic_active suppresses observer AudioTransition on no-op calls
    //    AND exiting mic keeps ambient tracks silent (`any_playing == false`, `enabled == true`).
    let t_noop_false = engine.set_mic_active(false).expect("noop mic off");
    assert!(!t_noop_false.mic_active);
    assert_eq!(
        audio_events.load(Ordering::SeqCst),
        0,
        "no-op set_mic_active(false) must emit 0 AudioTransition events"
    );

    let _ = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("enable rain");
    let before_mic_on = audio_events.load(Ordering::SeqCst);
    let t_mic_on = engine.set_mic_active(true).expect("mic on");
    assert!(t_mic_on.mic_active);
    assert_eq!(audio_events.load(Ordering::SeqCst), before_mic_on + 1);
    let t_noop_true = engine.set_mic_active(true).expect("noop mic on");
    assert_eq!(t_noop_true.transition_seq, t_mic_on.transition_seq);
    assert_eq!(
        audio_events.load(Ordering::SeqCst),
        before_mic_on + 1,
        "repeated set_mic_active(true) must emit 0 extra AudioTransition events"
    );
    let t_mic_off = engine.set_mic_active(false).expect("mic off");
    assert!(!t_mic_off.mic_active);
    assert_eq!(audio_events.load(Ordering::SeqCst), before_mic_on + 2);
    assert!(
        t_mic_off.ambient_mixer.tracks.iter().all(|t| !t.playing),
        "exiting mic must keep all ambient tracks paused (never auto-resume over silence)"
    );
    assert!(
        t_mic_off
            .ambient_mixer
            .tracks
            .iter()
            .any(|t| t.sound_id == FfiAmbientSoundId::Rain && t.enabled),
        "user ambient enabled preference remains preserved"
    );

    // 2. MAJOR-3: Rust-owned Main/Queue Repeat Studio on non-Hafs split verse (Bazzi 112:3 -> entries 3..=4)
    //    with 2,000 ms seek-settle guard and exact 0=infinite / N=N total passes semantics.
    let _ = engine
        .timestamps_cache_surah_json(
            "296".to_owned(),
            112,
            read_fixture_json("bazzi-296", 112),
            "r2".to_owned(),
        )
        .expect("cache bazzi 112");
    let raw_bazzi = engine
        .timestamps_raw_for_surah("296".to_owned(), 112)
        .expect("raw bazzi 112");
    assert_eq!(raw_bazzi.len(), 5);
    let e3 = raw_bazzi[2]; // entry 3
    let e4 = raw_bazzi[3]; // entry 4

    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track("bazzi-112", "Al-Ikhlas", 112, Some("296"))],
            0,
            true,
        )
        .expect("load main bazzi 112");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, e4.timestamp_to_ms + 5_000)
        .expect("track ready");

    let t_start_studio = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 112,
            from_ayah: 3,
            to_ayah: 3,
            verse_repeat_count: 2,
            range_repeat_count: 1,
            rewayat_id: Some("296".to_owned()),
            reciter_rewayah_name: Some("Albizi A'n Ibn Katheer".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start repeat studio");
    assert_eq!(
        t_start_studio.playback_state.repeat_mode,
        RepeatMode::AyahRange
    );
    assert!(t_start_studio.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms,
            }
        } if *position_ms == e3.timestamp_from_ms
    )));

    // Seek lands on entry 3 -> end of entry 3 MUST NOT loop (Bazzi 112:3 spans entries 3..=4!)
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_from_ms + 100,
            Some(10_100),
            true,
        )
        .expect("land e3");
    let t_e3_end = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_to_ms.saturating_sub(50),
            Some(11_000),
            true,
        )
        .expect("e3 end");
    assert!(
        t_e3_end.effects.is_empty(),
        "split Hafs 112:3 must not loop at end of Bazzi entry 3 before entry 4 completes"
    );

    // Advance into entry 4 -> end of entry 4 loops back to entry 3 (verse pass 1 -> 2)!
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_from_ms + 100,
            Some(12_000),
            true,
        )
        .expect("enter e4");
    let t_e4_loop = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(50),
            Some(13_500),
            true,
        )
        .expect("e4 end pass 1");
    assert!(t_e4_loop.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms,
            }
        } if *position_ms == e3.timestamp_from_ms
    )));
    assert_eq!(
        engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .verse_play_count,
        2
    );

    // Stale pre-seek tick 1,200ms later (< 2,000ms settle window) MUST NOT burn pass 2!
    let t_stale = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(20),
            Some(14_700),
            true,
        )
        .expect("stale pre-seek");
    assert!(t_stale.effects.is_empty());
    assert!(engine.audio_repeat_studio_snapshot().expect("snap").active);

    // Seek lands on entry 3, plays through entry 4 -> final pass completes & pauses Main!
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_from_ms + 80,
            Some(14_900),
            true,
        )
        .expect("land pass 2");
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_from_ms + 80,
            Some(16_000),
            true,
        )
        .expect("enter e4 pass 2");
    let t_done = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(50),
            Some(17_500),
            true,
        )
        .expect("complete pass 2");
    assert_eq!(t_done.playback_state.status, PlaybackStatus::Paused);
    assert_eq!(t_done.playback_state.repeat_mode, RepeatMode::Off);
    assert!(!engine.audio_repeat_studio_snapshot().expect("snap").active);

    // 3. MAJOR-4 + MINOR-5: Partial reciter catalog `has_surah` + 20 Hz resolved-rewayah cache invalidation!
    let partial_catalog_json = r#"[
      {
        "id": "partial-warsh-reciter",
        "name": "Partial Warsh Qari",
        "rewayat": [
          {
            "id": "777",
            "reciter_id": "partial-warsh-reciter",
            "name": "Warsh A'n Nafi'",
            "style": "murattal",
            "server": "https://cdn.example/777",
            "surah_total": 10,
            "surah_list": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            "has_timestamps": true
          }
        ]
      }
    ]"#;
    let _ = engine
        .timestamps_cache_surah_json(
            "777".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache 777 s1");
    // Before loading reciters catalog: timing_track_position_cached with None caches unknown rewayah at epoch 1.
    let pre_catalog = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_000, None, RewayahId::Hafs)
        .expect("pre-catalog track");
    assert_eq!(pre_catalog.mode, FfiTimingNumberingMode::Hafs);

    // Hot-load partial reciter catalog -> bumps `reciters_epoch`, invalidating cached `None` rewayah!
    let loaded = engine
        .load_reciters_json(partial_catalog_json.to_owned())
        .expect("load partial catalog");
    assert_eq!(loaded, 1);

    // Partial reciter missing 106/107/99/101/96 selects next smallest discriminating surahs inside 1..=10!
    let missing = engine.timing_missing_sample_surahs("777".to_owned(), None);
    assert!(!missing.is_empty());
    assert!(
        missing.iter().all(|s| (1..=10).contains(s)),
        "partial reciter missing sample surahs {missing:?} must be within catalog surah_list 1..=10"
    );
    assert!(!missing.contains(&106) && !missing.contains(&107));
    assert_eq!(
        engine.timing_discriminating_sample_surahs_for_rewayat("777".to_owned(), RewayahId::Warsh),
        missing
    );

    // 20 Hz steady-state tick now sees Warsh via updated catalog (and hits single-lock cache on repeat ticks)!
    let post_catalog = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_000, None, RewayahId::Hafs)
        .expect("post-catalog track");
    assert_eq!(
        post_catalog.mode,
        FfiTimingNumberingMode::Disabled,
        "after catalog identifies rewayat 777 as Warsh without set vote, ambiguous Fatiha must not coerce to Hafs"
    );
    let post_catalog_cached = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_050, None, RewayahId::Hafs)
        .expect("steady-state 20Hz cached hit");
    assert_eq!(post_catalog_cached.mode, FfiTimingNumberingMode::Disabled);

    // 4. MINOR-6 via FFI: mushaf_player_previous_verse clamps at active range_start!
    let _ = engine
        .timestamps_cache_surah_json(
            "hafs-r2".to_owned(),
            2,
            make_surah_json(2, 5),
            "r2".to_owned(),
        )
        .expect("cache hafs-r2 s2");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-r2".to_owned(),
            reciter_name: "Hafs R2".to_owned(),
            server_url: "https://cdn.example/hafs-r2".to_owned(),
            surah: 2,
            start_ayah: 2,
            range_start_surah: Some(2),
            range_start_ayah: Some(2),
            range_end_surah: Some(2),
            range_end_ayah: Some(4),
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("reciter-hafs-r2".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf r2");
    let t_prev = engine
        .mushaf_player_previous_verse()
        .expect("previous verse at range_start");
    assert_eq!(t_prev.mushaf_state.current_surah, 2);
    assert_eq!(
        t_prev.mushaf_state.current_ayah, 2,
        "previous_verse at range_start 2:2 must clamp to 2:2 instead of stepping to 2:1"
    );
}
