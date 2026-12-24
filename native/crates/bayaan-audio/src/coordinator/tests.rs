//! Unit tests for the audio coordinator.

use super::*;
use crate::queue::{RepeatPolicy, SleepTimer};
use bayaan_models::{PlaybackStatus, PlayerCommand, VerseKey};

fn surah_track(source: AudioSourceKind, surah: u16, title: &str) -> AudioTrack {
    AudioTrack {
        id: format!("{source:?}-s{surah}"),
        source,
        title: title.to_owned(),
        subtitle: "Al-Quran".to_owned(),
        artist: "Mahmoud Khalil Al-Husary".to_owned(),
        url: format!("https://cdn.example/{surah:03}.mp3"),
        local_path: None,
        artwork_url: Some("https://cdn.example/husary.jpg".to_owned()),
        duration_ms: Some(120_000),
        surah: Some(surah),
        ayah: None,
        reciter_id: Some("husary".to_owned()),
        rewayah_id: Some("hafs".to_owned()),
    }
}

fn ayah_track(surah: u16, ayah: u16) -> AudioTrack {
    AudioTrack {
        id: format!("mushaf-{surah}:{ayah}"),
        source: AudioSourceKind::Mushaf,
        title: format!("Surah {surah} • Ayah {ayah}"),
        subtitle: "Mushaf Recitation".to_owned(),
        artist: "Al-Minshawi".to_owned(),
        url: format!("https://cdn.example/{surah:03}{ayah:03}.mp3"),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(8_000),
        surah: Some(surah),
        ayah: Some(ayah),
        reciter_id: Some("minshawi".to_owned()),
        rewayah_id: Some("hafs".to_owned()),
    }
}

fn dhikr_item(idx: usize, title: &str, repeat_count: u16) -> AdhkarItemSpec {
    AdhkarItemSpec::new(
        AudioTrack {
            id: format!("dhikr-{idx}"),
            source: AudioSourceKind::Adhkar,
            title: title.to_owned(),
            subtitle: "Morning Adhkar".to_owned(),
            artist: "Hisnul Muslim".to_owned(),
            url: format!("https://cdn.example/dhikr/{idx}.mp3"),
            local_path: None,
            artwork_url: None,
            duration_ms: Some(15_000),
            surah: None,
            ayah: None,
            reciter_id: None,
            rewayah_id: None,
        },
        repeat_count,
    )
}

fn ambient_rain() -> AudioTrack {
    AudioTrack {
        id: "ambient-rain".to_owned(),
        source: AudioSourceKind::Ambient,
        title: "Soft Rain".to_owned(),
        subtitle: "Ambient".to_owned(),
        artist: "Bayaan".to_owned(),
        url: "asset://ambient/rain.mp3".to_owned(),
        local_path: Some("/ambient/rain.mp3".to_owned()),
        artwork_url: None,
        duration_ms: Some(60_000),
        surah: None,
        ayah: None,
        reciter_id: None,
        rewayah_id: None,
    }
}

fn last_lock_screen(effects: &[AudioEffect]) -> Option<(&LockScreenMetadata, RemoteCapabilities)> {
    effects.iter().rev().find_map(|e| match e {
        AudioEffect::UpdateLockScreen {
            metadata,
            capabilities,
        } => Some((metadata, *capabilities)),
        _ => None,
    })
}

#[test]
fn ambient_overlay_never_steals_lock_screen_from_main_mushaf_or_adhkar() {
    let mut coord = AudioCoordinator::new();

    // Ambient started when completely idle -> STILL never claims lock screen!
    let amb_idle = coord.set_ambient_track(ambient_rain(), true, 0.4);
    assert_eq!(coord.active_source(), None);
    assert!(coord.lock_screen_metadata().is_none());
    assert!(coord.ambient_state().is_playing);
    assert!(amb_idle.iter().all(|e| !matches!(
        e,
        AudioEffect::UpdateLockScreen { .. } | AudioEffect::ClearLockScreen
    )));

    // Start Main player while Ambient plays -> Main owns lock screen, Ambient keeps playing.
    let main_effects = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
        start_index: 0,
        auto_play: true,
    });
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
    assert!(coord.ambient_state().is_playing);
    let (meta, _) = last_lock_screen(&main_effects).expect("Main lock screen");
    assert_eq!(meta.source, AudioSourceKind::Main);

    // Adjusting, pausing, resuming, activating, or stopping Ambient NEVER touches Main lock screen.
    let vol_fx = coord.set_ambient_volume(0.25);
    assert_eq!(vol_fx, vec![AudioEffect::SetAmbientVolume { volume: 0.25 }]);
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    let act_fx = coord.handle_remote_command(PlayerCommand::ActivateSource {
        source: AudioSourceKind::Ambient,
    });
    assert!(act_fx.is_empty());
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    let stop_amb = coord.stop_ambient();
    assert_eq!(
        stop_amb,
        vec![AudioEffect::Stop {
            source: AudioSourceKind::Ambient
        }]
    );
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
    assert_eq!(
        coord.lock_screen_metadata().expect("still Main").source,
        AudioSourceKind::Main
    );
}

#[test]
fn mushaf_takes_over_from_main_and_paused_cross_surah_cue_never_steals_ownership() {
    let mut coord = AudioCoordinator::new();

    // 1. Main is playing Surah 1.
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 45_000);
    assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

    // 2. Mushaf starts playing Surah 2 -> pauses Main and takes over lock screen.
    let mushaf_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(2, 1), ayah_track(2, 2)],
        start_index: 0,
        auto_play: true,
    });
    assert!(mushaf_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    let (meta, _) = last_lock_screen(&mushaf_fx).expect("Mushaf lock screen");
    assert_eq!(meta.source, AudioSourceKind::Mushaf);
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

    // 3. RN #503 regression guard: paused cross-surah cue arrives for Main while Mushaf plays!
    let cue_fx = coord.cue_paused_track(
        AudioSourceKind::Main,
        vec![surah_track(AudioSourceKind::Main, 36, "Ya-Sin")],
        0,
    );
    // Main's queue updated silently, ZERO Pause(Mushaf), ZERO UpdateLockScreen(Main)!
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);
    assert!(cue_fx.iter().all(|e| !matches!(
        e,
        AudioEffect::Pause {
            source: AudioSourceKind::Mushaf
        } | AudioEffect::UpdateLockScreen { .. }
    )));
    assert_eq!(
        coord.lock_screen_metadata().expect("still Mushaf").source,
        AudioSourceKind::Mushaf
    );

    // Even if Mushaf is paused, a paused cross-surah cue on Main STILL does not steal ownership.
    let _ = coord.handle_remote_command(PlayerCommand::Pause);
    assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
    let cue_fx_2 = coord.cue_paused_track(
        AudioSourceKind::Main,
        vec![surah_track(AudioSourceKind::Main, 67, "Al-Mulk")],
        0,
    );
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert!(
        cue_fx_2
            .iter()
            .all(|e| !matches!(e, AudioEffect::UpdateLockScreen { .. }))
    );

    // 4. Mushaf surah-advance ALWAYS keeps/takes lock screen.
    let adv_fx = coord.advance_mushaf_surah(vec![ayah_track(3, 1), ayah_track(3, 2)]);
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    let (adv_meta, _) = last_lock_screen(&adv_fx).expect("Mushaf surah advance lock screen");
    assert_eq!(adv_meta.source, AudioSourceKind::Mushaf);
    assert!(adv_meta.title.contains("Surah 3"));
}

#[test]
fn adhkar_to_mushaf_handoff_never_flashes_main() {
    let mut coord = AudioCoordinator::new();

    // 1. Main plays Surah 18.
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 18, "Al-Kahf")],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 300_000);

    // 2. Main -> Adhkar.
    let adhkar_fx = coord
        .start_adhkar_session(
            "morning",
            "Morning Adhkar",
            vec![
                dhikr_item(1, "Ayat al-Kursi", 1),
                dhikr_item(2, "Al-Ikhlas", 3),
            ],
            0,
            true,
        )
        .expect("start adhkar");
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Adhkar));
    assert!(adhkar_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    // 3. Adhkar -> Mushaf direct handoff: MUST pause Adhkar, activate Mushaf, and NEVER emit Main!
    let handoff_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(2, 255)],
        start_index: 0,
        auto_play: true,
    });
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert!(handoff_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Adhkar
    }));
    assert!(
        handoff_fx.iter().all(|e| !matches!(
            e,
            AudioEffect::UpdateLockScreen { metadata, .. } if metadata.source == AudioSourceKind::Main
        )),
        "Main must NEVER flash on lock screen during Adhkar -> Mushaf handoff"
    );
    let (meta, _) = last_lock_screen(&handoff_fx).expect("Mushaf lock screen");
    assert_eq!(meta.source, AudioSourceKind::Mushaf);
}

#[test]
fn failed_mushaf_load_restores_main_cleanly_and_falls_back_to_idle_when_no_prior_owner() {
    // Case A: Main was active -> Mushaf enters Loading -> Mushaf fails -> Main restored Paused!
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 2, "Al-Baqarah")],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 600_000);

    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(2, 1)],
        start_index: 0,
        auto_play: true,
    });
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Loading);

    let fail_fx = coord.on_load_failed(AudioSourceKind::Mushaf, "offline 404");
    assert!(fail_fx.contains(&AudioEffect::Stop {
        source: AudioSourceKind::Mushaf
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
    let (meta, _) = last_lock_screen(&fail_fx).expect("restored Main lock screen");
    assert_eq!(meta.source, AudioSourceKind::Main);
    assert!(!meta.is_playing);

    // Case B: No prior owner -> Mushaf fails while Loading -> transitions Loading -> Idle + ClearLockScreen.
    let mut fresh = AudioCoordinator::new();
    let _ = fresh.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(1, 1)],
        start_index: 0,
        auto_play: true,
    });
    assert_eq!(fresh.playback_state().status, PlaybackStatus::Loading);

    let fresh_fail = fresh.on_load_failed(AudioSourceKind::Mushaf, "dns error");
    assert_eq!(fresh.active_source(), None);
    assert_eq!(fresh.playback_state().status, PlaybackStatus::Idle);
    assert!(fresh_fail.contains(&AudioEffect::ClearLockScreen));
}

// @ai-start
#[test]
fn mushaf_load_failing_after_buffering_reports_restores_main() {
    // Both platforms report buffering before a network load is ever ready.
    for buffering_reports in [&[true][..], &[true, false][..]] {
        let mut coord = AudioCoordinator::new();
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![surah_track(AudioSourceKind::Main, 2, "Al-Baqarah")],
            start_index: 0,
            auto_play: true,
        });
        let _ = coord.on_track_ready(AudioSourceKind::Main, 600_000);
        let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Mushaf,
            tracks: vec![ayah_track(2, 1)],
            start_index: 0,
            auto_play: true,
        });
        for &buffering in buffering_reports {
            let _ = coord.on_buffering(AudioSourceKind::Mushaf, buffering);
        }

        let fx = coord.on_load_failed(AudioSourceKind::Mushaf, "offline");
        assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
        assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
        let (meta, _) = last_lock_screen(&fx).expect("restored Main lock screen");
        assert_eq!(meta.source, AudioSourceKind::Main);
    }
}

#[test]
fn mushaf_failing_after_it_was_ready_stays_in_error() {
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(2, 1)],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_buffering(AudioSourceKind::Mushaf, true);
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
    let _ = coord.on_buffering(AudioSourceKind::Mushaf, false);
    let _ = coord.on_load_failed(AudioSourceKind::Mushaf, "decoder");
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Error);
}
// @ai-end

#[test]
fn adhkar_remote_commands_advance_rewind_respect_bounds_and_repeats() {
    let mut coord = AudioCoordinator::new();
    let items = vec![
        dhikr_item(1, "SubhanAllah", 2),
        dhikr_item(2, "Alhamdulillah", 3),
        dhikr_item(3, "Allahu Akbar", 1),
    ];
    let start_fx = coord
        .start_adhkar_session("morning", "Morning Adhkar", items, 0, true)
        .expect("start adhkar");
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    let (meta0, caps0) = last_lock_screen(&start_fx).expect("initial adhkar metadata");
    assert_eq!(meta0.source, AudioSourceKind::Adhkar);
    assert_eq!(meta0.title, "Morning Adhkar · 1 of 3");
    assert_eq!(meta0.album, "Morning Adhkar");
    assert!(caps0.can_next);
    assert!(!caps0.can_previous);
    assert!(caps0.can_seek);

    // Previous at lower bound (index 0, pos 0): stays safely at 0.
    let prev_bound = coord.handle_remote_command(PlayerCommand::SkipPrevious);
    let session = coord.adhkar_session().expect("session");
    assert_eq!(session.current_index, 0);
    assert_eq!(session.total_items, 3);
    let (_, caps_b) = last_lock_screen(&prev_bound).expect("caps at lower bound");
    assert!(!caps_b.can_previous);

    // Natural track end on item 0 (repeat_count = 2): increments current_repeat 1 -> 2, replays item 0!
    let rep_fx = coord.on_track_ended(AudioSourceKind::Adhkar);
    let session = coord.adhkar_session().expect("session");
    assert_eq!(session.current_index, 0);
    assert_eq!(session.current_repeat, 2);
    assert_eq!(session.repeat_count, 2);
    assert!(rep_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay {
            source: AudioSourceKind::Adhkar,
            track,
            ..
        } if track.id == "dhikr-1"
    )));
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    // Next natural track end on item 0 finishes repeats -> auto-advances to item 1 (repeat 1/3)!
    let auto_next = coord.on_track_ended(AudioSourceKind::Adhkar);
    let session = coord.adhkar_session().expect("session");
    assert_eq!(session.current_index, 1);
    assert_eq!(session.current_repeat, 1);
    assert_eq!(session.repeat_count, 3);
    let (meta1, caps1) = last_lock_screen(&auto_next).expect("item 1 lock screen");
    assert_eq!(meta1.title, "Morning Adhkar · 2 of 3");
    assert_eq!(meta1.album, "Morning Adhkar");
    assert!(caps1.can_next);
    assert!(caps1.can_previous);
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    // Remote SkipNext mid-session -> moves to last item (index 2), can_next becomes false!
    let next_fx = coord.handle_remote_command(PlayerCommand::SkipNext);
    let session = coord.adhkar_session().expect("session");
    assert_eq!(session.current_index, 2);
    assert_eq!(session.repeat_count, 1);
    let (meta2, caps2) = last_lock_screen(&next_fx).expect("item 2 lock screen");
    assert_eq!(meta2.title, "Morning Adhkar · 3 of 3");
    assert_eq!(meta2.album, "Morning Adhkar");
    assert!(!caps2.can_next);
    assert!(caps2.can_previous);
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    // Remote SkipNext at upper bound -> clamps at index 2 cleanly.
    let _ = coord.handle_remote_command(PlayerCommand::SkipNext);
    assert_eq!(coord.adhkar_session().expect("session").current_index, 2);

    // Remote SkipPrevious from index 2 -> rewinds to index 1 deterministically!
    let prev_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
    let session = coord.adhkar_session().expect("session");
    assert_eq!(session.current_index, 1);
    let (meta_back, _) = last_lock_screen(&prev_fx).expect("back to item 1");
    assert_eq!(meta_back.title, "Morning Adhkar · 2 of 3");
    assert_eq!(meta_back.album, "Morning Adhkar");

    // TogglePlayPause, SeekTo, and Stop work cleanly.
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 15_000);
    let pause_fx = coord.handle_remote_command(PlayerCommand::TogglePlayPause);
    assert!(pause_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Adhkar
    }));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);

    let seek_fx = coord.handle_remote_command(PlayerCommand::SeekTo { position_ms: 5_000 });
    assert!(seek_fx.contains(&AudioEffect::SeekToMs {
        source: AudioSourceKind::Adhkar,
        position_ms: 5_000
    }));

    let resume_fx = coord.handle_remote_command(PlayerCommand::TogglePlayPause);
    assert!(resume_fx.contains(&AudioEffect::Resume {
        source: AudioSourceKind::Adhkar
    }));

    let stop_fx = coord.handle_remote_command(PlayerCommand::Stop);
    assert_eq!(
        stop_fx,
        vec![
            AudioEffect::Stop {
                source: AudioSourceKind::Adhkar
            },
            AudioEffect::ClearLockScreen
        ]
    );
    assert_eq!(coord.active_source(), None);
}

#[test]
fn verse_ab_repeat_continuous_surah_advance_and_sleep_timers() {
    let mut coord = AudioCoordinator::new();

    // 1. Mushaf verse A-B repeat on 2:1..=2:2 with 1 repeat remaining.
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(2, 1), ayah_track(2, 2), ayah_track(2, 3)],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
    let _ = coord
        .set_verse_repeat_range(
            AudioSourceKind::Mushaf,
            VerseKey { surah: 2, ayah: 1 },
            VerseKey { surah: 2, ayah: 2 },
            1,
        )
        .expect("set verse A-B range");

    // 2:1 ends -> advances to 2:2.
    let fx1 = coord.on_track_ended(AudioSourceKind::Mushaf);
    assert!(fx1.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay { track, .. } if track.ayah == Some(2)
    )));
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

    // 2:2 ends -> loops back to 2:1 (remaining_repeats 1 -> 0).
    let fx2 = coord.on_track_ended(AudioSourceKind::Mushaf);
    assert!(fx2.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay { track, .. } if track.ayah == Some(1)
    )));
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

    // Second pass: 2:1 -> 2:2 -> completes range cleanly!
    let _ = coord.on_track_ended(AudioSourceKind::Mushaf);
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);
    let _ = coord.on_track_ended(AudioSourceKind::Mushaf);
    assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
    assert_eq!(coord.active_repeat_policy(), RepeatPolicy::Off);

    // 2. Main continuous surah advance + EndOfSurah sleep timer.
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![
            surah_track(AudioSourceKind::Main, 112, "Al-Ikhlas"),
            surah_track(AudioSourceKind::Main, 113, "Al-Falaq"),
            surah_track(AudioSourceKind::Main, 114, "An-Nas"),
        ],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 20_000);

    // Surah 112 finishes -> auto-advances continuously to Surah 113!
    let adv = coord.on_track_ended(AudioSourceKind::Main);
    assert!(adv.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay {
            source: AudioSourceKind::Main,
            track,
            ..
        } if track.surah == Some(113)
    )));
    let _ = coord.on_track_ready(AudioSourceKind::Main, 25_000);

    // Set EndOfSurah sleep timer -> when Surah 113 finishes, stops instead of advancing to 114!
    coord
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("set end of surah timer");
    let sleep_fx = coord.on_track_ended(AudioSourceKind::Main);
    assert!(sleep_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
    assert_eq!(coord.sleep_timer(), None);

    // 3. Minutes sleep timer countdown.
    let _ = coord.handle_remote_command(PlayerCommand::Play);
    coord
        .set_sleep_timer(Some(SleepTimer::Minutes(1)))
        .expect("1 min sleep timer");
    assert!(coord.on_sleep_timer_tick(30_000).is_empty());
    assert_eq!(
        coord.sleep_timer().expect("30s remaining").remaining_ms,
        Some(30_000)
    );
    let expired = coord.on_sleep_timer_tick(30_000);
    assert!(expired.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Paused);
    assert_eq!(coord.sleep_timer(), None);
}

#[test]
fn playback_rate_command_clamps_and_updates_lock_screen() {
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
        start_index: 0,
        auto_play: true,
    });
    let fx = coord.handle_remote_command(PlayerCommand::SetRate { rate: 3.5 });
    assert!(fx.contains(&AudioEffect::SetPlaybackRate {
        source: AudioSourceKind::Main,
        rate: 2.0
    }));
    assert_eq!(coord.playback_state().playback_rate, 2.0);
    assert_eq!(
        coord.lock_screen_metadata().expect("meta").playback_rate,
        2.0
    );
}

#[test]
fn full_bidirectional_source_transition_matrix_main_mushaf_adhkar() {
    let mut coord = AudioCoordinator::new();

    // Start Ambient overlay throughout the entire transition matrix.
    let _ = coord.set_ambient_track(ambient_rain(), true, 0.35);

    // 1. Main -> Mushaf
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![
            surah_track(AudioSourceKind::Main, 1, "Al-Fatihah"),
            surah_track(AudioSourceKind::Main, 2, "Al-Baqarah"),
        ],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 60_000);
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    let fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(1, 1), ayah_track(1, 2)],
        start_index: 0,
        auto_play: true,
    });
    assert!(fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

    // 2. Mushaf -> Main (resume Main explicitly)
    let to_main = coord.play_source(AudioSourceKind::Main);
    assert!(to_main.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Mushaf
    }));
    assert!(to_main.contains(&AudioEffect::Resume {
        source: AudioSourceKind::Main
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    // 3. Main -> Mushaf via play_source(Mushaf) resume ALWAYS retakes lock screen
    let resume_mushaf = coord.play_source(AudioSourceKind::Mushaf);
    assert!(resume_mushaf.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    assert!(resume_mushaf.contains(&AudioEffect::Resume {
        source: AudioSourceKind::Mushaf
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    let (meta, _) = last_lock_screen(&resume_mushaf).expect("Mushaf resumed lock screen");
    assert_eq!(meta.source, AudioSourceKind::Mushaf);

    // 4. Mushaf -> Adhkar
    let to_adhkar = coord
        .start_adhkar_session(
            "evening",
            "Evening Adhkar",
            vec![dhikr_item(1, "Evening Dhikr 1", 1)],
            0,
            true,
        )
        .expect("start evening adhkar");
    assert!(to_adhkar.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Mushaf
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Adhkar));
    let _ = coord.on_track_ready(AudioSourceKind::Adhkar, 12_000);

    // 5. Adhkar -> Main
    let back_to_main = coord.play_source(AudioSourceKind::Main);
    assert!(back_to_main.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Adhkar
    }));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    // Ambient remained uninterrupted through every single transition!
    assert!(coord.ambient_state().is_playing);
    assert!((coord.ambient_state().volume - 0.35).abs() < 0.001);
}

#[test]
fn mushaf_mid_surah_verse_end_does_not_fire_end_of_surah_sleep_timer_until_surah_boundary() {
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(112, 3), ayah_track(112, 4), ayah_track(113, 1)],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 5_000);
    coord
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("end of surah");

    // 112:3 -> 112:4 is mid-surah: timer must NOT stop yet!
    let mid_fx = coord.on_track_ended(AudioSourceKind::Mushaf);
    assert!(mid_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(112) && track.ayah == Some(4)
    )));
    assert!(coord.sleep_timer().is_some());
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 5_000);

    // 112:4 -> 113:1 crosses surah boundary: EndOfSurah sleep timer MUST pause cleanly!
    let boundary_fx = coord.on_track_ended(AudioSourceKind::Mushaf);
    assert!(boundary_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Mushaf
    }));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Ended);
    assert!(coord.sleep_timer().is_none());
}

#[test]
fn main_skip_previous_rewinds_when_at_index_zero_with_progress_and_buffering_transitions() {
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![
            surah_track(AudioSourceKind::Main, 1, "Al-Fatihah"),
            surah_track(AudioSourceKind::Main, 2, "Al-Baqarah"),
        ],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 40_000);

    // Buffering -> Playing
    let _ = coord.on_buffering(AudioSourceKind::Main, true);
    assert_eq!(coord.playback_state().status, PlaybackStatus::Buffering);
    let _ = coord.on_buffering(AudioSourceKind::Main, false);
    assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

    // Position update + SkipPrevious at index 0 rewinds to 0ms.
    let _ = coord.on_position_update(AudioSourceKind::Main, 18_500);
    assert!(coord.remote_capabilities().can_previous);
    let rewind_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
    assert!(rewind_fx.contains(&AudioEffect::SeekToMs {
        source: AudioSourceKind::Main,
        position_ms: 0
    }));

    // Seek beyond duration clamps cleanly to duration_ms.
    let seek_fx = coord.handle_remote_command(PlayerCommand::SeekTo {
        position_ms: 999_999,
    });
    assert!(seek_fx.contains(&AudioEffect::SeekToMs {
        source: AudioSourceKind::Main,
        position_ms: 40_000
    }));

    // SkipNext moves to Surah 2, SkipPrevious moves back to Surah 1.
    let next_fx = coord.handle_remote_command(PlayerCommand::SkipNext);
    assert!(next_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(2)
    )));
    let _ = coord.on_track_ready(AudioSourceKind::Main, 300_000);
    let prev_fx = coord.handle_remote_command(PlayerCommand::SkipPrevious);
    assert!(prev_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay { track, .. } if track.surah == Some(1)
    )));

    // ReleaseSource clears lock screen cleanly.
    let rel_fx = coord.handle_remote_command(PlayerCommand::ReleaseSource {
        source: AudioSourceKind::Main,
    });
    assert!(rel_fx.contains(&AudioEffect::ClearLockScreen));
    assert_eq!(coord.active_source(), None);
}

#[test]
fn ambient_loops_on_track_end_and_load_queue_ambient_never_steals_ownership() {
    let mut coord = AudioCoordinator::new();
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Mushaf,
        tracks: vec![ayah_track(1, 1)],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Mushaf, 8_000);

    let amb_q_fx = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Ambient,
        tracks: vec![ambient_rain()],
        start_index: 0,
        auto_play: true,
    });
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert!(
        amb_q_fx
            .iter()
            .all(|e| !matches!(e, AudioEffect::UpdateLockScreen { .. }))
    );

    // Ambient track end loops ambient silently without touching Mushaf.
    let loop_fx = coord.on_track_ended(AudioSourceKind::Ambient);
    assert!(loop_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay {
            source: AudioSourceKind::Ambient,
            ..
        }
    )));
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
}

#[test]
fn play_source_ignores_empty_channel_and_emits_single_lock_screen_update_on_resume() {
    let mut coord = AudioCoordinator::new();

    // Main is playing Surah 1; Mushaf & Adhkar have no loaded tracks yet.
    let _ = coord.handle_remote_command(PlayerCommand::LoadQueue {
        source: AudioSourceKind::Main,
        tracks: vec![surah_track(AudioSourceKind::Main, 1, "Al-Fatihah")],
        start_index: 0,
        auto_play: true,
    });
    let _ = coord.on_track_ready(AudioSourceKind::Main, 45_000);
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

    // Calling play_source or ActivateSource on an unloaded channel MUST no-op cleanly.
    assert!(coord.play_source(AudioSourceKind::Mushaf).is_empty());
    assert!(coord.play_source(AudioSourceKind::Adhkar).is_empty());
    assert!(
        coord
            .handle_remote_command(PlayerCommand::ActivateSource {
                source: AudioSourceKind::Mushaf
            })
            .is_empty()
    );
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));
    assert_eq!(coord.playback_state().status, PlaybackStatus::Playing);

    // Cue a paused Mushaf track (Main stays active), then resume Mushaf via play_source:
    // MUST emit exactly ONE UpdateLockScreen with is_playing == true (zero false->true flicker).
    // @ai-start
    // The cue leaves the shared native player on Main, so play_source loads the track.
    let cue_fx = coord.cue_paused_track(AudioSourceKind::Mushaf, vec![ayah_track(2, 1)], 0);
    assert!(cue_fx.is_empty());
    // @ai-end
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Main));

    let resume_fx = coord.play_source(AudioSourceKind::Mushaf);
    assert_eq!(coord.active_source(), Some(AudioSourceKind::Mushaf));
    assert!(resume_fx.contains(&AudioEffect::Pause {
        source: AudioSourceKind::Main
    }));
    // @ai-start
    assert_eq!(coord.playback_state().status, PlaybackStatus::Loading);
    assert!(resume_fx.iter().any(|e| matches!(
        e,
        AudioEffect::LoadAndPlay {
            source: AudioSourceKind::Mushaf,
            ..
        }
    )));
    // @ai-end

    let lock_screen_updates: Vec<_> = resume_fx
        .iter()
        .filter_map(|e| match e {
            AudioEffect::UpdateLockScreen { metadata, .. } => Some(metadata),
            _ => None,
        })
        .collect();
    assert_eq!(
        lock_screen_updates.len(),
        1,
        "play_source must emit exactly one UpdateLockScreen (no is_playing flicker)"
    );
    assert_eq!(lock_screen_updates[0].source, AudioSourceKind::Mushaf);
    assert!(lock_screen_updates[0].is_playing);
}
