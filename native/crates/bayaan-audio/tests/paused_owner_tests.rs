// @ai-generated
//! Which paused source gets the channel and lock screen back when another one goes away.
#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_audio::{
    AdhkarItemSpec, AudioChannel, AudioEffect, MushafAyahTiming, MushafPlaybackConfig,
    MushafPlayerEffect, MushafVerseEndpoint, RawAyahTimestamp, RepeatStudioConfig,
    RewayahVerseMapService, TimingNumbering, TimingNumberingMode, TimingSetClass,
    UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, PlaybackStatus, PlayerCommand, RewayahId, VerseKey,
};

fn track(id: &str, source: AudioSourceKind, surah: u16) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source,
        title: format!("Surah {surah}"),
        subtitle: "Hafs".to_owned(),
        artist: "Alafasy".to_owned(),
        url: format!("https://cdn.example/{surah:03}.mp3"),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(900_000),
        surah: Some(surah),
        ayah: None,
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: Some("hafs-1".to_owned()),
    }
}

fn main_track(id: &str, surah: u16) -> AudioTrack {
    track(id, AudioSourceKind::Main, surah)
}

fn timings(ayahs: u16) -> Vec<MushafAyahTiming> {
    (1..=ayahs)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 5_000,
            end_ms: u64::from(a) * 5_000,
        })
        .collect()
}

fn mushaf_config(surah: u16) -> MushafPlaybackConfig {
    MushafPlaybackConfig {
        rewayat_id: "hafs-1".to_owned(),
        reciter_id: Some("alafasy".to_owned()),
        reciter_name: "Alafasy".to_owned(),
        server_url: "https://cdn.example/afs".to_owned(),
        surah,
        start_ayah: 1,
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

/// Main playing `ids` (surahs 18, 19, ...) at `position_ms`.
fn playing_main(ids: &[&str], position_ms: u64) -> UnifiedAudioState {
    let mut state = UnifiedAudioState::new();
    let tracks = ids
        .iter()
        .zip(18u16..)
        .map(|(id, surah)| main_track(id, surah))
        .collect();
    let _ = state.load_queue(AudioSourceKind::Main, tracks, 0, true);
    let _ = state.on_track_ready(AudioSourceKind::Main, 900_000);
    let _ = state.sync_position_ms(AudioSourceKind::Main, position_ms);
    state
}

fn play_verse_queue(state: &mut UnifiedAudioState) {
    let _ = state.load_queue(
        AudioSourceKind::Mushaf,
        vec![track("verse", AudioSourceKind::Mushaf, 2)],
        0,
        true,
    );
}

fn lock_screen_updates(t: &UnifiedAudioTransition) -> Vec<AudioSourceKind> {
    t.effects
        .iter()
        .filter_map(|e| match e {
            UnifiedAudioEffect::Coordinator(AudioEffect::UpdateLockScreen { metadata, .. }) => {
                Some(metadata.source)
            }
            _ => None,
        })
        .collect()
}

fn has_effect(t: &UnifiedAudioTransition, effect: &AudioEffect) -> bool {
    t.effects
        .iter()
        .any(|e| matches!(e, UnifiedAudioEffect::Coordinator(c) if c == effect))
}

fn resumes_or_loads(t: &UnifiedAudioTransition) -> bool {
    t.effects.iter().any(|e| {
        matches!(
            e,
            UnifiedAudioEffect::Coordinator(
                AudioEffect::Resume { .. } | AudioEffect::LoadAndPlay { .. }
            ) | UnifiedAudioEffect::MushafPlayer(
                MushafPlayerEffect::ResumePlayer | MushafPlayerEffect::LoadSurahAudio { .. }
            )
        )
    })
}

fn assert_paused_main(t: &UnifiedAudioTransition, id: &str, position_ms: u64) {
    assert_eq!(t.active_channel, AudioChannel::Main);
    assert_eq!(t.playback_state.status, PlaybackStatus::Paused);
    assert_eq!(t.playback_state.position_ms, position_ms);
    assert_eq!(
        t.playback_state
            .current_track
            .as_ref()
            .map(|t| t.id.as_str()),
        Some(id)
    );
    assert!(t.lock_screen.as_ref().is_some_and(|m| !m.is_playing));
    assert_eq!(lock_screen_updates(t).last(), Some(&AudioSourceKind::Main));
    assert!(!has_effect(t, &AudioEffect::ClearLockScreen));
    assert!(!resumes_or_loads(t));
}

#[test]
fn ending_verse_queue_gives_the_player_back_to_paused_main() {
    for command in [
        PlayerCommand::ReleaseSource {
            source: AudioSourceKind::Mushaf,
        },
        PlayerCommand::Stop,
    ] {
        let mut state = playing_main(&["kahf"], 30_000);
        play_verse_queue(&mut state);
        let _ = state.on_track_ready(AudioSourceKind::Mushaf, 8_000);

        let t = state.dispatch_command(command);
        assert_paused_main(&t, "kahf", 30_000);

        // The shared native player still holds the verse: its reports are not Main's.
        let _ = state.sync_position_ms(AudioSourceKind::Main, 1_500);
        let t = state.on_track_ready(AudioSourceKind::Main, 8_000);
        assert_eq!(t.playback_state.position_ms, 30_000);
        assert_eq!(t.playback_state.duration_ms, 900_000);

        let t = state.dispatch_command(PlayerCommand::Play);
        assert!(has_effect(
            &t,
            &AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Main,
                track: main_track("kahf", 18),
                start_position_ms: 30_000,
                playback_rate: 1.0,
            }
        ));

        // Loaded again: reports count and Play after Pause is a plain resume.
        let _ = state.on_track_ready(AudioSourceKind::Main, 900_000);
        let t = state.sync_position_ms(AudioSourceKind::Main, 31_000);
        assert_eq!(t.playback_state.status, PlaybackStatus::Playing);
        assert_eq!(t.playback_state.position_ms, 31_000);
        let _ = state.dispatch_command(PlayerCommand::Pause);
        let t = state.dispatch_command(PlayerCommand::Play);
        assert!(has_effect(
            &t,
            &AudioEffect::Resume {
                source: AudioSourceKind::Main
            }
        ));
    }
}

#[test]
fn ending_verse_queue_without_main_goes_idle() {
    let mut state = UnifiedAudioState::new();
    play_verse_queue(&mut state);
    let t = state.dispatch_command(PlayerCommand::ReleaseSource {
        source: AudioSourceKind::Mushaf,
    });
    assert_eq!(t.active_channel, AudioChannel::Idle);
    assert!(has_effect(&t, &AudioEffect::ClearLockScreen));
}

#[test]
fn a_second_verse_load_that_fails_gives_the_player_back_to_main() {
    let mut state = playing_main(&["kahf"], 30_000);
    play_verse_queue(&mut state);
    let _ = state.on_track_ready(AudioSourceKind::Mushaf, 8_000);
    play_verse_queue(&mut state);
    let _ = state.on_buffering(AudioSourceKind::Mushaf, true);
    let t = state.on_load_failed(AudioSourceKind::Mushaf, "offline".to_owned());
    assert_paused_main(&t, "kahf", 30_000);
}

#[test]
fn word_clip_and_mic_hand_back_to_paused_main() {
    type Interrupt = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let interrupts: [Interrupt; 3] = [
        |s| {
            let _ = s
                .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
                .expect("word");
            s.on_word_ended()
        },
        |s| {
            let _ = s
                .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
                .expect("word");
            s.stop_word()
        },
        |s| {
            let _ = s.set_mic_active(true);
            s.set_mic_active(false)
        },
    ];
    for interrupt in interrupts {
        let mut state = playing_main(&["kahf", "maryam"], 720_000);
        let t = interrupt(&mut state);
        assert_paused_main(&t, "kahf", 720_000);
        assert_eq!(lock_screen_updates(&t).len(), 1);
        assert!(t.capabilities.can_seek && t.capabilities.can_next);

        let t = interrupt(&mut UnifiedAudioState::new());
        assert_eq!(t.active_channel, AudioChannel::Idle);
        assert!(lock_screen_updates(&t).is_empty());
    }
}

#[test]
fn word_clip_and_mic_hand_back_to_paused_mushaf_session() {
    for use_mic in [false, true] {
        let mut state = UnifiedAudioState::new();
        let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
        let t = if use_mic {
            let _ = state.set_mic_active(true);
            state.set_mic_active(false)
        } else {
            let _ = state
                .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
                .expect("word");
            state.on_word_ended()
        };
        assert_eq!(t.active_channel, AudioChannel::Mushaf);
        assert_eq!(t.playback_state.status, PlaybackStatus::Paused);
        assert_eq!(lock_screen_updates(&t), [AudioSourceKind::Mushaf]);
        assert!(!resumes_or_loads(&t));

        let t = state.mushaf_next_verse_with_lookup(|_, _| None);
        assert_eq!(t.mushaf_state.current_ayah, 2);
        let t = state.dispatch_command(PlayerCommand::Play);
        assert!(resumes_or_loads(&t));
    }
}

#[test]
fn mic_hands_back_to_main_when_verse_audio_was_stopped_meanwhile() {
    let mut state = playing_main(&["kahf"], 30_000);
    play_verse_queue(&mut state);
    let _ = state.set_mic_active(true);
    let _ = state.dispatch_command(PlayerCommand::ReleaseSource {
        source: AudioSourceKind::Mushaf,
    });
    assert_paused_main(&state.set_mic_active(false), "kahf", 30_000);
}

#[test]
fn word_clip_does_not_revive_a_mushaf_session_main_took_over_from() {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
    let _ = state.load_queue(AudioSourceKind::Main, vec![main_track("kahf", 18)], 0, true);
    let _ = state.dispatch_command(PlayerCommand::Stop);
    let _ = state
        .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
        .expect("word");
    assert_eq!(state.on_word_ended().active_channel, AudioChannel::Idle);
}

#[test]
fn queueing_into_empty_main_leaves_mushaf_playback_alone() {
    type Enqueue = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let enqueues: [Enqueue; 3] = [
        |s| s.queue_add(AudioSourceKind::Main, vec![main_track("baqarah", 2)]),
        |s| s.queue_play_next(AudioSourceKind::Main, main_track("baqarah", 2)),
        |s| {
            s.load_queue(
                AudioSourceKind::Main,
                vec![main_track("baqarah", 2)],
                0,
                false,
            )
        },
    ];
    for enqueue in enqueues {
        let mut state = UnifiedAudioState::new();
        let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
        let t = enqueue(&mut state);
        assert_eq!(t.active_channel, AudioChannel::Mushaf);
        assert_eq!(t.playback_state.status, PlaybackStatus::Playing);
        // Neither the lock screen nor the shared native player changes hands.
        assert!(t.effects.is_empty());
        assert_eq!(state.coordinator().active_source(), None);

        // The queued surah is there, paused, once the verses stop.
        let t = state.mushaf_stop();
        assert_paused_main(&t, "baqarah", 0);
        let t = state.dispatch_command(PlayerCommand::Play);
        assert!(resumes_or_loads(&t));
    }
}

#[test]
fn queueing_during_recitation_keeps_the_lock_screen_clear() {
    let mut state = UnifiedAudioState::new();
    let _ = state.set_mic_active(true);
    let t = state.queue_add(AudioSourceKind::Main, vec![main_track("baqarah", 2)]);
    assert_eq!(t.active_channel, AudioChannel::MicActive);
    assert!(lock_screen_updates(&t).is_empty());
    assert_paused_main(&state.set_mic_active(false), "baqarah", 0);
}

#[test]
fn queueing_works_normally_after_a_mushaf_session_ended() {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
    let _ = state.mushaf_stop();
    let t = state.queue_add(AudioSourceKind::Main, vec![main_track("baqarah", 2)]);
    assert_paused_main(&t, "baqarah", 0);
}

#[test]
fn stop_empties_main_so_the_next_added_surah_is_shown() {
    let mut state = playing_main(&["kahf"], 30_000);
    let t = state.dispatch_command(PlayerCommand::Stop);
    assert_eq!(t.active_channel, AudioChannel::Idle);
    assert!(state.coordinator().main_queue().is_empty());

    let t = state.queue_add(AudioSourceKind::Main, vec![main_track("baqarah", 2)]);
    assert_paused_main(&t, "baqarah", 0);
    assert!(t.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::LoadPaused {
            source: AudioSourceKind::Main,
            ..
        })
    )));
}

#[test]
fn stopped_main_does_not_come_back_after_other_audio() {
    type Session = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let sessions: [Session; 3] = [
        |s| {
            let _ = s.mushaf_start(mushaf_config(112), Some(timings(4)));
            s.mushaf_stop()
        },
        |s| {
            play_verse_queue(s);
            s.dispatch_command(PlayerCommand::ReleaseSource {
                source: AudioSourceKind::Mushaf,
            })
        },
        |s| {
            let item = AdhkarItemSpec::new(track("dhikr", AudioSourceKind::Adhkar, 112), 1);
            let _ = s
                .start_adhkar_session("morning", "Morning", vec![item], 0, true)
                .expect("adhkar");
            s.dispatch_command(PlayerCommand::Stop)
        },
    ];
    for session in sessions {
        let mut state = playing_main(&["kahf"], 30_000);
        let _ = state.dispatch_command(PlayerCommand::Stop);
        let t = session(&mut state);
        assert_eq!(t.active_channel, AudioChannel::Idle);
        assert!(t.lock_screen.is_none());
        assert!(has_effect(&t, &AudioEffect::ClearLockScreen));
    }
}

#[test]
fn play_during_a_word_clip_or_recitation_resumes_the_mushaf_session() {
    for command in [PlayerCommand::Play, PlayerCommand::TogglePlayPause] {
        for use_mic in [false, true] {
            let mut state = UnifiedAudioState::new();
            let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
            if use_mic {
                let _ = state.set_mic_active(true);
            } else {
                let _ = state
                    .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
                    .expect("word");
            }
            let t = state.dispatch_command(command.clone());
            assert_eq!(t.active_channel, AudioChannel::Mushaf);
            assert_eq!(t.playback_state.status, PlaybackStatus::Playing);
            assert!(resumes_or_loads(&t));
            assert!(!t.mic_active && t.word_state.is_none());
        }
    }
}

#[test]
fn stopping_adhkar_restores_main_even_if_a_mushaf_session_is_paused_behind_it() {
    let mut state = playing_main(&["kahf"], 30_000);
    let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
    let item = AdhkarItemSpec::new(track("dhikr", AudioSourceKind::Adhkar, 112), 1);
    let _ = state
        .start_adhkar_session("morning", "Morning", vec![item], 0, true)
        .expect("adhkar");
    let t = state.dispatch_command(PlayerCommand::Stop);
    assert_paused_main(&t, "kahf", 30_000);
}

#[test]
fn paused_cues_never_load_over_the_owner() {
    type Cue = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let cues: [Cue; 3] = [
        |s| {
            s.queue_jump_to(AudioSourceKind::Main, 1, false)
                .expect("jump")
        },
        |s| s.queue_remove(AudioSourceKind::Main, 0),
        |s| {
            let item = AdhkarItemSpec::new(track("dhikr", AudioSourceKind::Adhkar, 112), 1);
            s.start_adhkar_session("morning", "Morning", vec![item], 0, false)
                .expect("adhkar")
        },
    ];
    for (i, cue) in cues.into_iter().enumerate() {
        let mut state = playing_main(&["kahf", "maryam"], 30_000);
        let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
        let t = cue(&mut state);
        assert_eq!(t.active_channel, AudioChannel::Mushaf);
        assert!(t.effects.is_empty(), "{:?}", t.effects);

        if i < 2 {
            assert_paused_main(&state.mushaf_stop(), "maryam", 0);
            let t = state.dispatch_command(PlayerCommand::Play);
            assert!(resumes_or_loads(&t));
        }
    }
}

#[test]
fn repeat_studio_ignores_verse_audio_positions_after_the_hand_back() {
    let raw: Vec<RawAyahTimestamp> = (1..=4u16)
        .map(|a| RawAyahTimestamp {
            surah_number: 112,
            ayah_number: a,
            timestamp_from_ms: u64::from(a - 1) * 5_000,
            timestamp_to_ms: u64::from(a) * 5_000,
            duration_ms: 5_000,
        })
        .collect();
    let numbering = TimingNumbering::create(
        112,
        TimingNumberingMode::Hafs,
        None,
        "test",
        &raw,
        &RewayahVerseMapService::new(),
    );
    let mut state = UnifiedAudioState::new();
    let _ = state.load_queue(
        AudioSourceKind::Main,
        vec![main_track("ikhlas", 112)],
        0,
        true,
    );
    let _ = state.on_track_ready(AudioSourceKind::Main, 20_000);
    let _ = state
        .start_repeat_studio(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 112,
                from_ayah: 3,
                to_ayah: 3,
                verse_repeat_count: 0,
                range_repeat_count: 0,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(Arc::new(numbering)),
            false,
            None,
        )
        .expect("repeat studio");
    let _ = state.sync_position_ms(AudioSourceKind::Main, 12_000);
    play_verse_queue(&mut state);
    let _ = state.dispatch_command(PlayerCommand::ReleaseSource {
        source: AudioSourceKind::Mushaf,
    });
    let t = state.sync_position_ms(AudioSourceKind::Main, 16_000);
    assert!(t.effects.is_empty(), "{:?}", t.effects);
    assert_eq!(t.playback_state.position_ms, 12_000);
}

/// What a step under another source's channel asks of the player.
fn mushaf_effects(t: &UnifiedAudioTransition) -> Vec<&MushafPlayerEffect> {
    t.effects
        .iter()
        .filter_map(|e| match e {
            UnifiedAudioEffect::MushafPlayer(effect) => Some(effect),
            _ => None,
        })
        .collect()
}

/// A recitation of surah 112 that the main player then took the channel from.
fn mushaf_behind_playing_main() -> UnifiedAudioState {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
    let _ = state.load_queue(AudioSourceKind::Main, vec![main_track("kahf", 18)], 0, true);
    let _ = state.on_track_ready(AudioSourceKind::Main, 900_000);
    state
}

#[test]
fn reader_steps_move_a_paused_session_the_player_took_over_from() {
    let mut state = mushaf_behind_playing_main();

    let t = state.mushaf_next_verse_with_lookup(|_, _| None);
    assert_eq!(t.mushaf_state.current_ayah, 2);
    assert_eq!(t.mushaf_state.current_verse_keys, ["112:2"]);
    assert!(t.mushaf_state.paused);
    // The player and the lock screen stay with the surah that is playing.
    assert_eq!(t.active_channel, AudioChannel::Main);
    assert_eq!(t.playback_state.status, PlaybackStatus::Playing);
    assert!(t.effects.is_empty(), "{:?}", t.effects);

    let t = state.mushaf_previous_verse_with_lookup(|_, _| None);
    assert_eq!(t.mushaf_state.current_ayah, 1);
    let t = state.mushaf_previous_verse_with_lookup(|_, _| None);
    assert_eq!(t.mushaf_state.current_ayah, 1);
    assert!(t.effects.is_empty(), "{:?}", t.effects);

    let _ = state.mushaf_next_verse_with_lookup(|_, _| None);
    let t = state.mushaf_resume();
    assert_eq!(t.active_channel, AudioChannel::Mushaf);
    assert_eq!(t.playback_state.position_ms, 5_000);
    // A host that still holds the recitation seeks; one that reloads it starts at the same place.
    assert!(matches!(
        mushaf_effects(&t)[..],
        [
            MushafPlayerEffect::ResumePlayer,
            MushafPlayerEffect::SeekToMs {
                position_ms: 5_000,
                surah: 112,
                ayah: 2,
            },
            ..
        ]
    ));

    // Only the first resume after a step seeks.
    let _ = state.mushaf_pause();
    let t = state.mushaf_resume();
    assert!(
        !mushaf_effects(&t)
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::SeekToMs { .. }))
    );
}

#[test]
fn a_step_moves_the_player_while_it_still_holds_the_recitation() {
    for use_mic in [false, true] {
        let mut state = UnifiedAudioState::new();
        let _ = state.mushaf_start(mushaf_config(112), Some(timings(4)));
        if use_mic {
            let _ = state.set_mic_active(true);
        } else {
            let _ = state
                .play_word(VerseKey { surah: 2, ayah: 1 }, 1, None)
                .expect("word");
        }
        let t = state.mushaf_next_verse_with_lookup(|_, _| None);
        assert_eq!(t.mushaf_state.current_ayah, 2);
        assert_eq!(t.mic_active, use_mic);
        assert!(matches!(
            mushaf_effects(&t)[..],
            [MushafPlayerEffect::SeekToMs {
                position_ms: 5_000,
                ..
            }]
        ));
        assert!(lock_screen_updates(&t).is_empty());
    }
}

#[test]
fn a_step_into_the_next_surah_hands_the_host_its_track_without_loading_over_the_player() {
    let mut state = mushaf_behind_playing_main();
    for _ in 0..3 {
        let _ = state.mushaf_next_verse_with_lookup(|_, _| None);
    }

    // Timings that would arrive now are not loaded, so the verse stays where it is.
    let t = state.mushaf_next_verse_with_lookup(|_, _| None);
    assert_eq!(t.mushaf_state.current_surah, 112);
    assert_eq!(t.mushaf_state.current_ayah, 4);
    assert!(t.mushaf_state.has_timestamps);
    assert!(t.effects.is_empty(), "{:?}", t.effects);

    let t = state.mushaf_next_verse_with_lookup(|_, _| Some(timings(5)));
    assert_eq!(t.mushaf_state.current_surah, 113);
    assert_eq!(t.mushaf_state.current_ayah, 1);
    assert!(t.mushaf_state.paused);
    assert_eq!(t.active_channel, AudioChannel::Main);
    assert!(lock_screen_updates(&t).is_empty());
    assert!(matches!(
        mushaf_effects(&t)[..],
        [MushafPlayerEffect::LoadSurahAudio {
            surah: 113,
            ayah: 1,
            auto_play: false,
            ..
        }]
    ));
    assert!(resumes_or_loads(&state.mushaf_resume()));
}

#[test]
fn a_step_past_the_range_ends_a_session_without_touching_the_player() {
    let mut state = UnifiedAudioState::new();
    let mut config = mushaf_config(112);
    config.range_start = Some(MushafVerseEndpoint {
        surah: 112,
        ayah: 1,
    });
    config.range_end = Some(MushafVerseEndpoint {
        surah: 112,
        ayah: 2,
    });
    let _ = state.mushaf_start(config, Some(timings(4)));
    let _ = state.load_queue(AudioSourceKind::Main, vec![main_track("kahf", 18)], 0, true);

    let _ = state.mushaf_next_verse_with_lookup(|_, _| None);
    let t = state.mushaf_next_verse_with_lookup(|_, _| None);
    assert!(!t.mushaf_state.active);
    assert_eq!(t.active_channel, AudioChannel::Main);
    assert!(lock_screen_updates(&t).is_empty());
    assert!(matches!(
        mushaf_effects(&t)[..],
        [MushafPlayerEffect::StopPlayer]
    ));
}

fn warsh_config(surah: u16) -> MushafPlaybackConfig {
    MushafPlaybackConfig {
        rewayat_id: "warsh-1".to_owned(),
        reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
        mushaf_rewayah: RewayahId::Warsh,
        ..mushaf_config(surah)
    }
}

// Surah 103 has as many verses in Warsh as in Hafs, so its numbering waits for the vote on the set.
#[test]
fn a_step_into_a_surah_that_waits_for_the_numbering_vote_loads_it_when_the_vote_is_in() {
    let mut state = UnifiedAudioState::new();
    let config = MushafPlaybackConfig {
        start_ayah: 8,
        ..warsh_config(102)
    };
    let _ = state.mushaf_start(config, Some(timings(8)));
    let _ = state.load_queue(AudioSourceKind::Main, vec![main_track("kahf", 18)], 0, true);
    let _ = state.on_track_ready(AudioSourceKind::Main, 900_000);

    let t = state.mushaf_next_verse_with_lookup(|_, _| Some(timings(3)));
    assert_eq!(t.mushaf_state.current_surah, 103);
    assert!(t.mushaf_state.paused);
    assert!(!t.mushaf_state.has_timestamps);
    assert!(matches!(
        mushaf_effects(&t)[..],
        [MushafPlayerEffect::FetchTimingVoteSamples { .. }]
    ));

    // The vote of another set loads nothing.
    let other = state.mushaf_complete_timing_vote("hafs-1", TimingSetClass::Hafs);
    assert!(other.effects.is_empty(), "{:?}", other.effects);

    let t = state.mushaf_complete_timing_vote("warsh-1", TimingSetClass::Riwayah);
    assert!(matches!(
        mushaf_effects(&t)[..],
        [MushafPlayerEffect::LoadSurahAudio {
            surah: 103,
            ayah: 1,
            auto_play: false,
            ..
        }]
    ));
    assert!(t.mushaf_state.has_timestamps);
    assert!(t.mushaf_state.paused);
    // The player and the lock screen stay with the surah that is playing.
    assert_eq!(t.active_channel, AudioChannel::Main);
    assert_eq!(t.playback_state.status, PlaybackStatus::Playing);
    assert!(lock_screen_updates(&t).is_empty());
    assert!(resumes_or_loads(&state.mushaf_resume()));
}

#[test]
fn a_start_waiting_for_the_vote_is_not_loaded_behind_the_source_that_took_over() {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(warsh_config(103), Some(timings(3)));
    let _ = state.load_queue(AudioSourceKind::Main, vec![main_track("kahf", 18)], 0, true);

    let t = state.mushaf_complete_timing_vote("warsh-1", TimingSetClass::Riwayah);
    assert!(t.effects.is_empty(), "{:?}", t.effects);
    assert!(matches!(
        mushaf_effects(&state.mushaf_resume())[..],
        [.., MushafPlayerEffect::FetchTimestamps { surah: 103, .. }]
    ));
}
