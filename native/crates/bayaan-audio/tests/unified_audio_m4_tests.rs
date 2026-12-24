#![deny(clippy::unwrap_used)]

use bayaan_audio::{
    AdhkarItemSpec, AmbientSoundId, AudioChannel, AudioEffect, AudioNoticeKind, AudioSessionMode,
    CARPLAY_PLAYBACK_SPEED_PRESETS, MushafAyahTiming, MushafPlaybackConfig, MushafPlayerEffect,
    MushafVerseEndpoint, PLAYBACK_SPEED_PRESETS, SKIP_PREVIOUS_REWIND_THRESHOLD_MS,
    SLEEP_TIMER_PRESET_MINUTES, SleepTimer, UnifiedAudioEffect, UnifiedAudioState,
    sanitize_loadable_artwork_url, selected_sleep_timer_option,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, PlaybackStatus, PlayerCommand, RepeatMode, RewayahId, VerseKey,
};

fn make_track(id: &str, title: &str, surah: u16, rewayah: Option<&str>) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source: AudioSourceKind::Main,
        title: title.to_owned(),
        subtitle: "Alafasy".to_owned(),
        artist: "Mishary Alafasy".to_owned(),
        url: format!("https://cdn.thebayaan.com/audio/{surah:03}.mp3"),
        local_path: None,
        artwork_url: Some("https://cdn.thebayaan.com/art/alafasy.jpg".to_owned()),
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: rewayah.map(str::to_owned),
        surah: Some(surah),
        ayah: None,
        duration_ms: Some(120_000),
    }
}

fn make_adhkar_items(count: usize) -> Vec<AdhkarItemSpec> {
    (1..=count)
        .map(|i| {
            AdhkarItemSpec::new(
                AudioTrack {
                    id: format!("dhikr-{i}"),
                    source: AudioSourceKind::Adhkar,
                    title: format!("Dhikr {i}"),
                    subtitle: "Morning Adhkar".to_owned(),
                    artist: "Hisnul Muslim".to_owned(),
                    url: format!("https://cdn.thebayaan.com/adhkar/{i}.mp3"),
                    local_path: None,
                    artwork_url: None,
                    reciter_id: None,
                    rewayah_id: None,
                    surah: None,
                    ayah: None,
                    duration_ms: Some(15_000),
                },
                1,
            )
        })
        .collect()
}

fn surah_timings(ayahs: u16) -> Vec<MushafAyahTiming> {
    (1..=ayahs)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 5_000 + 1_000,
            end_ms: u64::from(a) * 5_000 + 1_000,
        })
        .collect()
}

fn make_mushaf_cfg(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
    MushafPlaybackConfig {
        rewayat_id: "hafs-1".to_owned(),
        reciter_id: Some("alafasy".to_owned()),
        reciter_name: "Mishary Alafasy".to_owned(),
        server_url: "https://server8.mp3quran.net/afs".to_owned(),
        surah,
        start_ayah,
        range_start: None,
        range_end: None,
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
        mushaf_rewayah: RewayahId::Hafs,
        start_unit: None,
        range_units: None,
    }
}

#[test]
fn issue_503_lock_screen_handover_matrix_across_main_mushaf_and_adhkar() {
    let mut state = UnifiedAudioState::new();

    // 1. Start Main playing Surah 1 -> Main owns lock screen
    let t_main = state.load_queue(
        AudioSourceKind::Main,
        vec![
            make_track("s1", "Al-Fatihah", 1, Some("hafs")),
            make_track("s2", "Al-Baqarah", 2, Some("hafs")),
        ],
        0,
        true,
    );
    assert_eq!(t_main.active_channel, AudioChannel::Main);
    assert_eq!(
        t_main.lock_screen.as_ref().map(|m| m.title.as_str()),
        Some("Al-Fatihah")
    );
    let _ = state.on_track_ready(AudioSourceKind::Main, 120_000);

    // 2. Start Adhkar Play-All (3 items) -> atomically pauses Main, Adhkar owns lock screen with Next/Prev controls!
    let t_adhkar = state
        .start_adhkar_session(
            "morning".to_owned(),
            "Morning Adhkar".to_owned(),
            make_adhkar_items(3),
            0,
            true,
        )
        .expect("start adhkar");
    assert_eq!(t_adhkar.active_channel, AudioChannel::Adhkar);
    assert!(t_adhkar.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::Pause {
            source: AudioSourceKind::Main
        })
    )));
    assert_eq!(
        t_adhkar.adhkar_track_controls.map(|c| (c.previous, c.next)),
        Some((false, true))
    );
    let _ = state.on_track_ready(AudioSourceKind::Adhkar, 15_000);

    // Adhkar Next / Previous remote commands advance and rewind cleanly!
    let t_next = state.dispatch_command(PlayerCommand::SkipNext);
    assert_eq!(
        t_next.adhkar_track_controls.map(|c| (c.previous, c.next)),
        Some((true, true))
    );
    assert_eq!(
        t_next.lock_screen.as_ref().map(|m| m.title.as_str()),
        Some("Morning Adhkar · 2 of 3")
    );
    assert_eq!(
        t_next.lock_screen.as_ref().map(|m| m.album.as_str()),
        Some("Morning Adhkar")
    );
    // CarPlay mode suppresses duplicate iOS Adhkar next/prev track controls
    let t_car = state.set_car_mode(true);
    assert!(t_car.car_mode);
    assert!(t_car.adhkar_track_controls.is_none());
    let _ = state.set_car_mode(false);

    // 3. #503 Invariant 1: Adhkar -> Mushaf takeover MUST NOT flash Main metadata on lock screen!
    let t_mushaf = state.mushaf_start_with_lookup(make_mushaf_cfg(112, 1), |_, s| {
        if s == 112 {
            Some(surah_timings(4))
        } else {
            None
        }
    });
    assert_eq!(t_mushaf.active_channel, AudioChannel::Mushaf);
    assert!(
        !t_mushaf.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::UpdateLockScreen { metadata, .. })
                if metadata.title == "Al-Fatihah"
        )),
        "Adhkar -> Mushaf takeover must NEVER flash Main lock screen"
    );
    assert_eq!(
        t_mushaf.lock_screen.as_ref().map(|m| m.artist.as_str()),
        Some("Mishary Alafasy")
    );

    // 4. #503 Invariant 3: Paused Mushaf cross-surah cue MUST keep paused AND keep lock screen!
    let _ = state.mushaf_pause();
    let t_cue = state
        .mushaf_next_verse_with_lookup(|_, s| Some(surah_timings(if s == 113 { 5 } else { 4 })));
    assert!(t_cue.mushaf_state.paused);
    // Jump all the way to 112:4, then step across boundary into 113:1 while paused
    let _ = state.mushaf_next_verse_with_lookup(|_, _| Some(surah_timings(4)));
    let _ = state.mushaf_next_verse_with_lookup(|_, _| Some(surah_timings(4)));
    let t_cross = state.mushaf_next_verse_with_lookup(|_, s| {
        if s == 113 {
            Some(surah_timings(5))
        } else {
            None
        }
    });
    assert_eq!(t_cross.mushaf_state.current_surah, 113);
    assert_eq!(t_cross.mushaf_state.current_ayah, 1);
    assert!(
        t_cross.mushaf_state.paused,
        "paused cross-surah cue must stay paused"
    );
    assert!(t_cross.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio {
            surah: 113,
            ayah: 1,
            auto_play: false,
            ..
        })
    )));
    assert!(
        !t_cross.effects.iter().any(|e| matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::PausePlayer)
        )),
        "paused cross-surah cue must load paused directly without loadAndPlay+PausePlayer blip"
    );
    assert_eq!(t_cross.active_channel, AudioChannel::Mushaf);

    // 4b. Mushaf duration/position & buffering sync into lock screen and playback_state!
    let t_ready = state.on_track_ready(AudioSourceKind::Mushaf, 42_000);
    assert!(t_ready.transition_seq > t_cross.transition_seq);
    assert_eq!(
        t_ready.lock_screen.as_ref().map(|m| m.duration_ms),
        Some(42_000)
    );
    let _ = state.mushaf_resume();
    let t_buf = state.on_buffering(AudioSourceKind::Mushaf, true);
    assert_eq!(t_buf.playback_state.status, PlaybackStatus::Buffering);
    let t_ext_pause = state.on_external_pause(AudioSourceKind::Mushaf);
    assert_eq!(t_ext_pause.playback_state.status, PlaybackStatus::Paused);
    assert!(t_ext_pause.mushaf_state.paused);

    // 5. #503 Invariant 2: Main takes over from paused Mushaf; stale Mushaf actions must NOT steal lock screen back!
    let t_main_resume = state.dispatch_command(PlayerCommand::ActivateSource {
        source: AudioSourceKind::Main,
    });
    assert_eq!(t_main_resume.active_channel, AudioChannel::Main);
    let t_stale_mushaf = state.mushaf_next_verse_with_lookup(|_, _| Some(surah_timings(5)));
    assert_eq!(
        t_stale_mushaf.active_channel,
        AudioChannel::Main,
        "paused Mushaf must never steal ownership back from Main"
    );
    assert!(t_stale_mushaf.effects.is_empty());

    // 6. #503 Invariant 5: Failed Mushaf load restores prior Main in Paused state cleanly!
    let t_loading = state.mushaf_start(make_mushaf_cfg(114, 1), None);
    assert_eq!(t_loading.active_channel, AudioChannel::Mushaf);
    let t_failed = state.mushaf_on_load_failed("network offline".to_owned());
    assert_eq!(t_failed.active_channel, AudioChannel::Main);
    assert_eq!(t_failed.playback_state.status, PlaybackStatus::Paused);
    assert!(
        t_failed
            .notices
            .iter()
            .any(|n| n.kind == AudioNoticeKind::PlaybackFailure)
    );

    // 7. Artwork URL sanitizer matches LockScreenService.ts (`https://`, `http://`, `file://` only)
    assert_eq!(
        sanitize_loadable_artwork_url(Some("https://cdn.thebayaan.com/a.jpg")).as_deref(),
        Some("https://cdn.thebayaan.com/a.jpg")
    );
    assert_eq!(
        sanitize_loadable_artwork_url(Some("file:///var/mobile/art.png")).as_deref(),
        Some("file:///var/mobile/art.png")
    );
    assert_eq!(
        sanitize_loadable_artwork_url(Some("/local/no-scheme.png")),
        None
    );
    assert_eq!(
        sanitize_loadable_artwork_url(Some("data:image/png;base64,AAA")),
        None
    );
}

#[test]
fn mic_active_exclusion_stress_test_across_all_channels_and_7_ambient_tracks() {
    let mut state = UnifiedAudioState::new();

    // Enable ALL 7 ambient tracks
    for sound in AmbientSoundId::ALL {
        let t = state.set_ambient(sound, 0.45, true);
        assert!(
            t.ambient_mixer
                .tracks
                .iter()
                .any(|a| a.sound_id == sound && a.enabled && a.playing)
        );
    }

    // Stress cycle 25 rounds alternating Main / Mushaf / Adhkar / Word with MicActive!
    for round in 0..25u32 {
        match round % 4 {
            0 => {
                let t = state.load_queue(
                    AudioSourceKind::Main,
                    vec![make_track("s1", "Al-Fatihah", 1, Some("hafs"))],
                    0,
                    true,
                );
                assert_eq!(t.active_channel, AudioChannel::Main);
                assert!(!t.mic_active);
            }
            1 => {
                let t = state.mushaf_start(make_mushaf_cfg(112, 1), Some(surah_timings(4)));
                assert_eq!(t.active_channel, AudioChannel::Mushaf);
                assert!(!t.mic_active);
            }
            2 => {
                let t = state
                    .start_adhkar_session(
                        "evening".to_owned(),
                        "Evening".to_owned(),
                        make_adhkar_items(2),
                        0,
                        true,
                    )
                    .expect("adhkar");
                assert_eq!(t.active_channel, AudioChannel::Adhkar);
                assert!(!t.mic_active);
            }
            _ => {
                let t = state
                    .play_word(VerseKey { surah: 1, ayah: 1 }, 1, None)
                    .expect("word");
                assert_eq!(t.active_channel, AudioChannel::Word);
                assert!(!t.mic_active);
            }
        }

        // Activating Mic MUST enforce strict mutual exclusion, pause ALL 7 ambient tracks,
        // and switch OS session to MicCapture.
        let t_mic = state.set_mic_active(true);
        assert!(t_mic.mic_active);
        assert_eq!(t_mic.active_channel, AudioChannel::MicActive);
        assert_eq!(t_mic.session_mode, AudioSessionMode::MicCapture);
        assert!(
            t_mic.ambient_mixer.tracks.iter().all(|a| !a.playing),
            "round {round}: zero ambient tracks may play during MicActive"
        );
        assert!(
            t_mic.lock_screen.is_none(),
            "MicActive must not own lock-screen controls"
        );

        // Starting an ambient track while mic is active MUST remain silent (not playing)
        let t_amb_muted = state.set_ambient(AmbientSoundId::Rain, 0.7, true);
        assert!(t_amb_muted.mic_active);
        assert!(t_amb_muted.ambient_mixer.tracks.iter().all(|a| !a.playing));

        // Exiting Mic returns cleanly to Playback/Inactive session
        let t_exit = state.set_mic_active(false);
        assert!(!t_exit.mic_active);
        assert_ne!(t_exit.active_channel, AudioChannel::MicActive);
    }
}

#[test]
fn queue_shuffle_repeat_ab_studio_sleep_timer_speed_and_rewayah_notices() {
    let mut state = UnifiedAudioState::new();

    // 1. Exact presets parity
    assert_eq!(
        PLAYBACK_SPEED_PRESETS,
        [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
    );
    assert_eq!(CARPLAY_PLAYBACK_SPEED_PRESETS, [0.75, 1.0, 1.25, 1.5]);
    assert_eq!(SLEEP_TIMER_PRESET_MINUTES, [5, 15, 30, 45, 60]);
    assert_eq!(selected_sleep_timer_option(Some(14.0), 15), Some(15));
    assert_eq!(selected_sleep_timer_option(Some(60.0), 60), Some(60));
    assert_eq!(selected_sleep_timer_option(Some(22.0), 22), None);

    // 2. Load 3 tracks + Play Next + Add + Reorder + Shuffle (keeps current at index 0!) + Unshuffle
    let t0 = state.load_queue(
        AudioSourceKind::Main,
        vec![
            make_track("s1", "Al-Fatihah", 1, Some("hafs")),
            make_track("s2", "Al-Baqarah", 2, Some("warsh")),
            make_track("s3", "Ali 'Imran", 3, Some("al-kisai")),
        ],
        0,
        true,
    );
    // Cold start suppresses PlayingRewayahSwitch toast!
    assert!(
        !t0.notices
            .iter()
            .any(|n| n.kind == AudioNoticeKind::PlayingRewayahSwitch),
        "cold start must not emit PlayingRewayahSwitch toast"
    );

    let _ = state.queue_play_next(
        AudioSourceKind::Main,
        make_track("s112", "Al-Ikhlas", 112, Some("hafs")),
    );
    let _ = state.queue_add(
        AudioSourceKind::Main,
        vec![make_track("s114", "An-Nas", 114, Some("hafs"))],
    );
    let (q, _) = state.queue_for(AudioSourceKind::Main).expect("main queue");
    assert_eq!(q.len(), 5);
    assert_eq!(q.tracks()[1].id, "s112");
    assert_eq!(q.tracks()[4].id, "s114");

    // Reorder index 4 -> index 2
    let _ = state
        .queue_reorder(AudioSourceKind::Main, 4, 2)
        .expect("reorder");
    let (q, _) = state.queue_for(AudioSourceKind::Main).expect("main queue");
    assert_eq!(q.tracks()[2].id, "s114");

    // Fisher-Yates shuffle MUST pin currently playing track ("s1") at index 0
    let _ = state.queue_shuffle(AudioSourceKind::Main, 42);
    let (q, _) = state.queue_for(AudioSourceKind::Main).expect("main queue");
    assert!(q.is_shuffled());
    assert_eq!(q.current_index(), 0);
    assert_eq!(q.tracks()[0].id, "s1");

    // Unshuffle restores original order while keeping current track selected
    let _ = state.queue_unshuffle(AudioSourceKind::Main);
    let (q, _) = state.queue_for(AudioSourceKind::Main).expect("main queue");
    assert!(!q.is_shuffled());
    assert_eq!(q.tracks()[0].id, "s1");

    // Jump to Warsh track ("s2") -> emits PlayingRewayahSwitch notice!
    let idx_warsh = q
        .tracks()
        .iter()
        .position(|t| t.id == "s2")
        .expect("warsh track index");
    let t_warsh = state
        .queue_jump_to(AudioSourceKind::Main, idx_warsh, true)
        .expect("jump warsh");
    assert!(
        t_warsh
            .notices
            .iter()
            .any(|n| n.kind == AudioNoticeKind::PlayingRewayahSwitch
                && n.rewayah == Some(RewayahId::Warsh)),
        "switching to Warsh track must emit PlayingRewayahSwitch"
    );

    // Jump to unbundled Al-Kisa'i track ("s3") -> emits PlayingRewayahFallbackToHafs notice!
    let (q, _) = state.queue_for(AudioSourceKind::Main).expect("main queue");
    let idx_kisai = q
        .tracks()
        .iter()
        .position(|t| t.id == "s3")
        .expect("kisai track index");
    let t_kisai = state
        .queue_jump_to(AudioSourceKind::Main, idx_kisai, true)
        .expect("jump kisai");
    assert!(
        t_kisai
            .notices
            .iter()
            .any(|n| n.kind == AudioNoticeKind::PlayingRewayahFallbackToHafs),
        "switching to unbundled rewayah track must emit PlayingRewayahFallbackToHafs"
    );

    // SkipPrevious when position > 3000ms rewinds to 0 instead of jumping to previous track!
    let _ = state.on_track_ready(AudioSourceKind::Main, 120_000);
    let _ = state.sync_position_ms(
        AudioSourceKind::Main,
        SKIP_PREVIOUS_REWIND_THRESHOLD_MS + 500,
    );
    let t_rewind = state.dispatch_command(PlayerCommand::SkipPrevious);
    assert!(t_rewind.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs {
            source: AudioSourceKind::Main,
            position_ms: 0
        })
    )));

    // Repeat mode cycling: Off -> All -> One -> Off
    assert_eq!(state.playback_state().repeat_mode, RepeatMode::Off);
    let t_r1 = state.cycle_repeat_mode();
    assert_eq!(t_r1.playback_state.repeat_mode, RepeatMode::All);
    let t_r2 = state.cycle_repeat_mode();
    assert_eq!(t_r2.playback_state.repeat_mode, RepeatMode::One);
    let t_r3 = state.cycle_repeat_mode();
    assert_eq!(t_r3.playback_state.repeat_mode, RepeatMode::Off);

    // 3. Sleep Timer EndOfSurah on Mushaf + Ambient pause on expiry
    let _ = state.set_ambient(AmbientSoundId::Wind, 0.5, true);
    let mut cfg = make_mushaf_cfg(112, 4);
    cfg.verse_repeat = 2; // Final verse repeat on EOF must NOT override EndOfSurah sleep timer!
    let _ = state.mushaf_start(cfg, Some(surah_timings(4)));
    let _ = state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("sleep timer");
    let t_end = state.mushaf_on_surah_ended_with_lookup(|_, _| Some(surah_timings(5)));
    assert!(t_end.mushaf_state.paused);
    assert!(t_end.ambient_mixer.tracks.iter().all(|a| !a.playing));

    // 4. Mushaf A-B Repeat Studio: verse_repeat + cross-surah range_repeat + clean counter reset
    let mut ab_cfg = make_mushaf_cfg(112, 3);
    ab_cfg.range_start = Some(MushafVerseEndpoint {
        surah: 112,
        ayah: 3,
    });
    ab_cfg.range_end = Some(MushafVerseEndpoint {
        surah: 113,
        ayah: 1,
    });
    ab_cfg.verse_repeat = 2;
    ab_cfg.range_repeat = 2;
    let _ = state.mushaf_start(ab_cfg, Some(surah_timings(4)));
    // Settle 2 ticks (start_ayah == 3 seeked > 0)
    let _ = state.mushaf_tick_with_lookup(11_000, |_, _| None);
    let _ = state.mushaf_tick_with_lookup(11_200, |_, _| None);
    // Approaching end of 112:3 (end_ms = 16_000) repeats 112:3 once (play_count 1 -> 2)
    let t_vrep = state.mushaf_tick_with_lookup(15_960, |_, _| None);
    assert_eq!(t_vrep.mushaf_state.verse_play_count, 2);
    // Changing repeat counts mid-session cleanly resets play counters back to 1!
    let t_reset = state.mushaf_set_repeat_counts(3, 4);
    assert_eq!(t_reset.mushaf_state.verse_repeat_count, 3);
    assert_eq!(t_reset.mushaf_state.range_repeat_count, 4);
    assert_eq!(t_reset.mushaf_state.verse_play_count, 1);
    assert_eq!(t_reset.mushaf_state.range_play_count, 1);

    // 5. Saved rewayah fallback notice
    let t_fb = state.report_saved_rewayah_fallback(RewayahId::Warsh);
    assert!(
        t_fb.notices
            .iter()
            .any(|n| n.kind == AudioNoticeKind::SavedRewayahFallback
                && n.rewayah == Some(RewayahId::Warsh))
    );
}
