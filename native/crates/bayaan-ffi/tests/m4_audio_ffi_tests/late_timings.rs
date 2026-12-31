// @ai-generated
//! Timings that arrive late, short ayat, the end of a file and deferred seeks.

use super::*;

#[test]
fn ffi_m4_r4_major1_timeout_bg_vote_major2_short_ayah_major3_eof_pause_major4_deferred_seek() {
    let dir = TempDir::new("m4_r4_regressions");
    let user_db_path = dir.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");

    // 1. MAJOR-1: Post-timeout background set-level vote MUST upgrade immediately from Unknown
    //    to Riwayah once discriminating sample surahs finish caching in `timestamps_v5.db`,
    //    while preserving 5-min retry cooldown throttling for repeated failures!
    let _ = engine
        .timestamps_cache_surah_json(
            "14".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache warsh-14 fatiha");

    let timed_out_verdict = engine
        .timing_complete_set_vote("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()), true)
        .expect("timeout vote");
    assert_eq!(timed_out_verdict, FfiTimingSetClass::Unknown);
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        Some(FfiTimingSetClass::Unknown)
    );
    assert!(
        engine
            .timing_missing_sample_surahs("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()))
            .is_empty(),
        "active retry cooldown must suppress duplicate sample fetches right after timeout"
    );

    // Background downloads finish populating the 5 discriminating Warsh sample surahs:
    for sample_surah in [96u16, 99, 101, 106, 107] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14".to_owned(),
                sample_surah,
                read_fixture_json("warsh-14", sample_surah),
                "r2".to_owned(),
            )
            .expect("cache warsh-14 sample");
    }
    let upgraded_verdict = engine
        .timing_complete_set_vote("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()), false)
        .expect("background vote complete");
    assert_eq!(
        upgraded_verdict,
        FfiTimingSetClass::Riwayah,
        "background vote completion after timeout must immediately upgrade to Riwayah"
    );
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        Some(FfiTimingSetClass::Riwayah)
    );
    let fatiha_mapping = engine
        .timing_resolve_local_surah_numbering(
            "14".to_owned(),
            1,
            Some("Warsh A'n Nafi'".to_owned()),
            RewayahId::Warsh,
        )
        .expect("resolve fatiha")
        .expect("fatiha present");
    assert_eq!(fatiha_mapping.mode, FfiTimingNumberingMode::Riwayah);

    // Control: repeated failure (< 3 samples cached) keeps cooldown active!
    let _ = engine
        .timing_complete_set_vote(
            "warsh-offline".to_owned(),
            Some("Warsh A'n Nafi'".to_owned()),
            true,
        )
        .expect("offline timeout");
    let still_unknown = engine
        .timing_complete_set_vote(
            "warsh-offline".to_owned(),
            Some("Warsh A'n Nafi'".to_owned()),
            false,
        )
        .expect("offline bg fail");
    assert_eq!(still_unknown, FfiTimingSetClass::Unknown);
    assert!(
        engine
            .timing_missing_sample_surahs(
                "warsh-offline".to_owned(),
                Some("Warsh A'n Nafi'".to_owned())
            )
            .is_empty(),
        "failed background vote must preserve 5-min retry cooldown throttling"
    );

    // 2. MAJOR-2 via FFI: Short ayah 20:1 (541ms: 140..681) executes all 3 repeats cleanly!
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track("taha-20", "Ta-Ha", 20, Some("hafs-taha"))],
            0,
            true,
        )
        .expect("load surah 20");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, 120_000)
        .expect("ready surah 20");
    let raw_20 = vec![
        FfiRawAyahTiming {
            surah: 20,
            ayah: 1,
            timestamp_from_ms: 140,
            timestamp_to_ms: 681,
            duration_ms: 541,
        },
        FfiRawAyahTiming {
            surah: 20,
            ayah: 2,
            timestamp_from_ms: 681,
            timestamp_to_ms: 4_500,
            duration_ms: 3_819,
        },
    ];
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 20,
            from_ayah: 1,
            to_ayah: 1,
            verse_repeat_count: 3,
            range_repeat_count: 1,
            rewayat_id: Some("hafs-taha".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: raw_20,
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start 20:1 studio");
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(1_100), true)
        .expect("land pass 1");
    let t_p1 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 561, Some(1_510), true)
        .expect("end pass 1");
    assert!(t_p1.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                position_ms: 140,
                ..
            }
        }
    )));
    // Stale pre-seek ticks (590, 620, 660 ms) must NOT prematurely terminate 3x repeat!
    for (i, stale) in [590u64, 620, 660].into_iter().enumerate() {
        let t_stale = engine
            .audio_repeat_studio_tick(
                AudioSourceKind::Main,
                stale,
                Some(1_560 + (i as u64) * 50),
                true,
            )
            .expect("stale tick");
        assert!(t_stale.effects.is_empty());
        assert_eq!(
            engine
                .audio_repeat_studio_snapshot()
                .expect("snap")
                .verse_play_count,
            2
        );
    }
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(1_800), true)
        .expect("land pass 2");
    let t_p2 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 565, Some(2_215), true)
        .expect("end pass 2");
    assert!(t_p2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                position_ms: 140,
                ..
            }
        }
    )));
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(2_300), true)
        .expect("land pass 3");
    let t_p3 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 565, Some(2_715), true)
        .expect("end pass 3");
    assert_eq!(t_p3.playback_state.status, PlaybackStatus::Paused);
    assert!(!engine.audio_repeat_studio_snapshot().expect("snap").active);

    // 3. MAJOR-4 via FFI: Uncached surah `from_ayah > 1` deferred seek via
    //    `audio_repeat_studio_attach_timings` AND legacy `audio_repeat_studio_set_timings` + tick,
    //    plus MINOR-2 (no unconditional `PauseAllAmbient` on RepeatStudio `CompleteAndPause`)!
    let _ = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("enable ambient");
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track(
                "baqara-2",
                "Al-Baqarah",
                2,
                Some("uncached-hafs"),
            )],
            0,
            true,
        )
        .expect("load surah 2");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, 600_000)
        .expect("ready surah 2");
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 3,
            to_ayah: 4,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            rewayat_id: Some("uncached-hafs".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start uncached surah 2 studio");
    assert!(
        engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .pending_initial_seek
    );
    let raw_s2: Vec<FfiRawAyahTiming> = (1..=5u16)
        .map(|a| FfiRawAyahTiming {
            surah: 2,
            ayah: a,
            timestamp_from_ms: u64::from(a - 1) * 3_000 + 1_000,
            timestamp_to_ms: u64::from(a) * 3_000 + 1_000,
            duration_ms: 3_000,
        })
        .collect();
    let t_attach = engine
        .audio_repeat_studio_attach_timings(
            2,
            Some("uncached-hafs".to_owned()),
            Some("Hafs A'n Assem".to_owned()),
            raw_s2.clone(),
        )
        .expect("attach timings");
    assert!(t_attach.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 7_000,
            }
        }
    )));
    assert!(
        !engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .pending_initial_seek
    );
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 7_050, Some(5_100), true)
        .expect("land 2:3");
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 10_200, Some(8_200), true)
        .expect("enter 2:4");
    let t_complete = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 12_920, Some(10_920), true)
        .expect("complete 2:3-4");
    assert_eq!(t_complete.playback_state.status, PlaybackStatus::Paused);
    assert!(
        !t_complete
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::PauseAllAmbient)),
        "CompleteAndPause must not unconditionally emit PauseAllAmbient (MINOR-2)"
    );

    // Also verify legacy `audio_repeat_studio_set_timings` + first `tick` triggers deferred seek!
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 3,
            to_ayah: 4,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            rewayat_id: Some("uncached-hafs".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("restart uncached surah 2 studio");
    let snap_after_set = engine
        .audio_repeat_studio_set_timings(
            2,
            Some("uncached-hafs".to_owned()),
            Some("Hafs A'n Assem".to_owned()),
            raw_s2,
        )
        .expect("legacy set timings");
    assert!(snap_after_set.pending_initial_seek);
    let t_first_tick = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 300, Some(12_000), true)
        .expect("first tick deferred seek");
    assert!(t_first_tick.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 7_000,
            }
        }
    )));

    // 4. MAJOR-1 (Mushaf path) + MAJOR-3 via FFI:
    //    (a) `mushaf_player_complete_timing_vote(..., true)` timeout -> sample surahs arrive ->
    //        `mushaf_player_complete_timing_vote(..., false)` upgrades cleanly!
    let _ = engine
        .timestamps_cache_surah_json(
            "14-mushaf-bg".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache warsh mushaf-bg fatiha");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "14-mushaf-bg".to_owned(),
            reciter_name: "Warsh SlowNet".to_owned(),
            server_url: "https://cdn.example/14-bg".to_owned(),
            surah: 1,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: Some(RewayahId::Warsh),
            reciter_id: Some("warsh-slow".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf warsh slow");
    let t_mushaf_timeout = engine
        .mushaf_player_complete_timing_vote("14-mushaf-bg".to_owned(), true)
        .expect("mushaf vote timeout");
    assert_eq!(
        t_mushaf_timeout.mushaf_state.numbering_mode,
        FfiTimingNumberingMode::Disabled
    );
    for sample_surah in [96u16, 99, 101, 106, 107] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14-mushaf-bg".to_owned(),
                sample_surah,
                read_fixture_json("warsh-14", sample_surah),
                "r2".to_owned(),
            )
            .expect("cache warsh mushaf-bg sample");
    }
    let _ = engine
        .mushaf_player_complete_timing_vote("14-mushaf-bg".to_owned(), false)
        .expect("mushaf vote bg upgrade");
    assert_eq!(
        engine.timing_known_set_class(
            "14-mushaf-bg".to_owned(),
            Some("Warsh A'n Nafi'".to_owned())
        ),
        Some(FfiTimingSetClass::Riwayah),
        "mushaf_player_complete_timing_vote(false) after timeout must upgrade set class immediately"
    );

    //    (b) Mushaf `on_external_pause` followed by `mushaf_player_on_surah_ended`
    //        resets `paused == false` and keeps Lock Screen `is_playing == true`!
    let _ = engine
        .timestamps_cache_surah_json(
            "hafs-eof-ffi".to_owned(),
            1,
            make_surah_json(1, 7),
            "r2".to_owned(),
        )
        .expect("cache hafs-eof-ffi s1");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-eof-ffi".to_owned(),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/afs".to_owned(),
            surah: 1,
            start_ayah: 7,
            range_start_surah: Some(1),
            range_start_ayah: Some(5),
            range_end_surah: Some(1),
            range_end_ayah: Some(7),
            verse_repeat: 1,
            range_repeat: 2,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("alafasy".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf eof");
    let t_paused = engine
        .audio_unified_on_external_pause(AudioSourceKind::Mushaf)
        .expect("external pause");
    assert!(t_paused.mushaf_state.paused);
    let t_eof = engine
        .mushaf_player_on_surah_ended()
        .expect("surah ended repeat");
    assert!(!t_eof.mushaf_state.paused);
    assert_eq!(t_eof.playback_state.status, PlaybackStatus::Playing);
    assert_eq!(t_eof.lock_screen.as_ref().map(|l| l.is_playing), Some(true));
}

// A verse step under another source's channel into a surah that waits for the set's vote settles it
// from the samples on the device, and hands the host the surah paused.
#[test]
fn ffi_step_behind_main_into_a_surah_waiting_for_the_vote_loads_it() {
    let dir = TempDir::new("m4_step_vote");
    let user_db_path = dir.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");
    for surah in [1u16, 2, 96, 99, 101, 106, 107] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14".to_owned(),
                surah,
                read_fixture_json("warsh-14", surah),
                "r2".to_owned(),
            )
            .expect("cache warsh-14");
    }

    // Al-Baqarah needs no vote. The range goes back from its second verse to Al-Fatihah, which does.
    let started = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "14".to_owned(),
            reciter_name: "Warsh".to_owned(),
            server_url: "https://cdn.example/14".to_owned(),
            surah: 2,
            start_ayah: 2,
            range_start_surah: Some(1),
            range_start_ayah: Some(1),
            range_end_surah: Some(2),
            range_end_ayah: Some(2),
            verse_repeat: 1,
            range_repeat: 2,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: Some(RewayahId::Warsh),
            reciter_id: Some("warsh".to_owned()),
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
        })
        .expect("start mushaf");
    assert!(started.mushaf_state.has_timestamps);
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track("kahf", "Al-Kahf", 18, Some("hafs-1"))],
            0,
            true,
        )
        .expect("load main");

    let stepped = engine.mushaf_player_next_verse().expect("next verse");
    assert_eq!(stepped.active_channel, FfiAudioChannel::Main);
    assert_eq!(stepped.mushaf_state.current_surah, 1);
    assert!(stepped.mushaf_state.paused);
    assert!(stepped.mushaf_state.has_timestamps);
    assert!(
        matches!(
            stepped.effects.as_slice(),
            [FfiUnifiedAudioEffect::MushafPlayer {
                effect: FfiMushafPlayerEffect::LoadSurahAudio {
                    surah: 1,
                    auto_play: false,
                    ..
                }
            }]
        ),
        "{:?}",
        stepped.effects
    );
}
