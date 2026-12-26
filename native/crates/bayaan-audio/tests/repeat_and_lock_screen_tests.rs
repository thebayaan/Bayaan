// @ai-generated
//! What ending Repeat Studio leaves behind, what each pause publishes to the lock screen, and
//! what a player that is not playing keeps to itself.
#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_audio::{
    AdhkarItemSpec, AmbientSoundId, AudioChannel, AudioEffect, AudioNoticeKind, AudioSessionMode,
    MushafAyahTiming, MushafPlaybackConfig, MushafPlayerEffect, MushafVerseEndpoint,
    RawAyahTimestamp, RepeatStudioConfig, RewayahVerseMapService, SleepTimer, TimingNumbering,
    TimingNumberingMode, TimingSetClass, UnifiedAudioEffect, UnifiedAudioState,
    UnifiedAudioTransition,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, LockScreenMetadata, PlaybackStatus, PlayerCommand, RepeatMode,
    RewayahId, VerseKey,
};

const DURATION_MS: u64 = 12_000;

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
        duration_ms: Some(DURATION_MS),
        surah: Some(surah),
        ayah: None,
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: Some("hafs-1".to_owned()),
    }
}

/// A track of a verse-repeat queue, which starts at `ayah` of `surah`.
fn verse_track(surah: u16, ayah: u16) -> AudioTrack {
    let mut t = track(&format!("m{surah}:{ayah}"), AudioSourceKind::Mushaf, surah);
    t.ayah = Some(ayah);
    t
}

fn main_tracks(ids: &[&str]) -> Vec<AudioTrack> {
    ids.iter()
        .zip(112u16..)
        .map(|(id, surah)| track(id, AudioSourceKind::Main, surah))
        .collect()
}

fn playing_main(ids: &[&str]) -> UnifiedAudioState {
    let mut state = UnifiedAudioState::new();
    let _ = state.load_queue(AudioSourceKind::Main, main_tracks(ids), 0, true);
    let _ = state.on_track_ready(AudioSourceKind::Main, DURATION_MS);
    state
}

/// Surah 112 in four verses of three seconds.
fn ikhlas_numbering() -> Arc<TimingNumbering> {
    let raw: Vec<RawAyahTimestamp> = (1..=4u16)
        .map(|ayah| RawAyahTimestamp {
            surah_number: 112,
            ayah_number: ayah,
            timestamp_from_ms: u64::from(ayah - 1) * 3_000,
            timestamp_to_ms: u64::from(ayah) * 3_000,
            duration_ms: 3_000,
        })
        .collect();
    Arc::new(TimingNumbering::create(
        112,
        TimingNumberingMode::Hafs,
        None,
        "",
        &raw,
        &RewayahVerseMapService::new(),
    ))
}

fn start_studio(
    state: &mut UnifiedAudioState,
    source: AudioSourceKind,
    (surah, from_ayah, to_ayah): (u16, u16, u16),
    numbering: Option<Arc<TimingNumbering>>,
) -> UnifiedAudioTransition {
    state
        .start_repeat_studio(
            RepeatStudioConfig {
                source,
                surah,
                from_ayah,
                to_ayah,
                verse_repeat_count: 1,
                range_repeat_count: 0,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            numbering,
            true,
            Some(1_000),
        )
        .expect("studio")
}

fn timings(ayahs: u16) -> Vec<MushafAyahTiming> {
    (1..=ayahs)
        .map(|ayah| MushafAyahTiming {
            ayah,
            start_ms: u64::from(ayah - 1) * 5_000,
            end_ms: u64::from(ayah) * 5_000,
        })
        .collect()
}

/// Timings that skip verse 3, so a surah read in Shu'bah cannot be tracked.
fn untrackable_timings() -> Vec<MushafAyahTiming> {
    [1u16, 2, 4]
        .into_iter()
        .zip(0u64..)
        .map(|(ayah, i)| MushafAyahTiming {
            ayah,
            start_ms: i * 5_000,
            end_ms: (i + 1) * 5_000,
        })
        .collect()
}

fn mushaf_config(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
    MushafPlaybackConfig {
        rewayat_id: "hafs-1".to_owned(),
        reciter_id: Some("alafasy".to_owned()),
        reciter_name: "Alafasy".to_owned(),
        server_url: "https://cdn.example/afs".to_owned(),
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

/// A reciter whose verses are matched against the timing numbers.
fn shubah_config(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
    let mut config = mushaf_config(surah, start_ayah);
    config.reciter_rewayah_name = Some("Shu'bah A'n Assem".to_owned());
    config
}

fn coordinator_effects(t: &UnifiedAudioTransition) -> Vec<&AudioEffect> {
    t.effects
        .iter()
        .filter_map(|e| match e {
            UnifiedAudioEffect::Coordinator(effect) => Some(effect),
            _ => None,
        })
        .collect()
}

/// `(track id, start position)` of the `LoadAndPlay` in `t`, if there is one.
fn loaded(t: &UnifiedAudioTransition) -> Option<(&str, u64)> {
    coordinator_effects(t).into_iter().find_map(|e| match e {
        AudioEffect::LoadAndPlay {
            track,
            start_position_ms,
            ..
        } => Some((track.id.as_str(), *start_position_ms)),
        _ => None,
    })
}

fn seeks_to(t: &UnifiedAudioTransition) -> Option<u64> {
    coordinator_effects(t).into_iter().find_map(|e| match e {
        AudioEffect::SeekToMs { position_ms, .. } => Some(*position_ms),
        _ => None,
    })
}

fn resumes(t: &UnifiedAudioTransition) -> bool {
    coordinator_effects(t)
        .into_iter()
        .any(|e| matches!(e, AudioEffect::Resume { .. }))
}

fn published(t: &UnifiedAudioTransition) -> Option<&LockScreenMetadata> {
    coordinator_effects(t).into_iter().find_map(|e| match e {
        AudioEffect::UpdateLockScreen { metadata, .. } => Some(metadata),
        _ => None,
    })
}

fn loads_surah_audio(t: &UnifiedAudioTransition) -> bool {
    t.effects.iter().any(|e| {
        matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio { .. })
        )
    })
}

fn fetches_timings(t: &UnifiedAudioTransition) -> bool {
    t.effects.iter().any(|e| {
        matches!(
            e,
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
        )
    })
}

// ── Ending Repeat Studio ────────────────────────────────────────────────────

#[test]
fn ending_the_studio_with_another_command_takes_its_range_off_the_queue() {
    type End = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let ends: [(&str, End); 5] = [
        ("load", |s| {
            s.load_queue(AudioSourceKind::Main, main_tracks(&["c"]), 0, true)
        }),
        ("next", |s| s.dispatch_command(PlayerCommand::SkipNext)),
        ("jump", |s| {
            s.queue_jump_to(AudioSourceKind::Main, 1, true)
                .expect("jump")
        }),
        ("mushaf", |s| {
            let _ = s.mushaf_start(mushaf_config(112, 1), Some(timings(4)));
            s.mushaf_stop()
        }),
        ("clear", |s| {
            let _ = s.queue_clear(AudioSourceKind::Main);
            s.queue_add(AudioSourceKind::Main, main_tracks(&["c"]))
        }),
    ];
    for (name, end) in ends {
        let mut state = playing_main(&["a", "b"]);
        let started = start_studio(&mut state, AudioSourceKind::Main, (112, 1, 2), None);
        assert_eq!(started.playback_state.repeat_mode, RepeatMode::AyahRange);

        let t = end(&mut state);
        assert!(!state.repeat_studio_snapshot().active, "{name}");
        assert_eq!(t.playback_state.repeat_mode, RepeatMode::Off, "{name}");
    }
}

#[test]
fn a_dhikr_leaves_the_verse_range_of_the_quran_player() {
    type Aimed = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    // The apps set the repeat mode of every dhikr they start.
    let at_the_dhikr: [(&str, Aimed); 5] = [
        ("repeat off", |s| {
            s.dispatch_command(PlayerCommand::SetRepeatMode {
                mode: RepeatMode::Off,
            })
        }),
        ("repeat button", UnifiedAudioState::cycle_repeat_mode),
        ("seek", |s| {
            s.dispatch_command(PlayerCommand::SeekTo { position_ms: 500 })
        }),
        ("next", |s| s.dispatch_command(PlayerCommand::SkipNext)),
        ("stop", |s| s.dispatch_command(PlayerCommand::Stop)),
    ];
    let dhikr = |id: &str| AdhkarItemSpec::new(track(id, AudioSourceKind::Adhkar, 1), 1);
    for (name, aimed) in at_the_dhikr {
        let mut state = playing_main(&["a", "b"]);
        let _ = start_studio(
            &mut state,
            AudioSourceKind::Main,
            (112, 2, 3),
            Some(ikhlas_numbering()),
        );
        let _ = state.sync_position_ms_at(AudioSourceKind::Main, 4_000, Some(10_000), false);
        let set = state.repeat_studio_snapshot();
        let _ = state
            .start_adhkar_session(
                "morning",
                "Morning",
                vec![dhikr("d1"), dhikr("d2")],
                0,
                true,
            )
            .expect("session");
        let _ = aimed(&mut state);
        let _ = state.sync_position_ms_at(AudioSourceKind::Adhkar, 9_500, Some(20_000), false);
        assert_eq!(state.repeat_studio_snapshot(), set, "{name}");

        // Back in front, the end of verse 3 leads to the start of verse 2 again.
        let _ = state.dispatch_command(PlayerCommand::ActivateSource {
            source: AudioSourceKind::Main,
        });
        let played = state.dispatch_command(PlayerCommand::Play);
        assert_eq!(
            played.playback_state.repeat_mode,
            RepeatMode::AyahRange,
            "{name}"
        );
        let _ = state.on_track_ready(AudioSourceKind::Main, DURATION_MS);
        let t = state.sync_position_ms_at(AudioSourceKind::Main, 9_000, Some(30_000), false);
        assert_eq!(seeks_to(&t), Some(3_000), "{name}");
    }
}

#[test]
fn verse_playback_goes_on_to_the_next_surah_after_the_studio_is_replaced() {
    let mut state = UnifiedAudioState::new();
    let _ = state.load_queue(AudioSourceKind::Mushaf, vec![verse_track(2, 5)], 0, true);
    let _ = start_studio(&mut state, AudioSourceKind::Mushaf, (2, 5, 7), None);

    let _ = state.load_queue(
        AudioSourceKind::Mushaf,
        vec![verse_track(2, 8), verse_track(3, 1)],
        0,
        true,
    );
    let ended = state.on_track_ended(AudioSourceKind::Mushaf);
    assert_eq!(loaded(&ended), Some(("m3:1", 0)));
}

#[test]
fn the_studio_loops_the_surah_while_a_mushaf_session_is_paused_behind_it() {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(mushaf_config(1, 1), Some(timings(7)));
    let _ = state.load_queue(AudioSourceKind::Main, main_tracks(&["a", "b"]), 0, true);
    let _ = state.on_track_ready(AudioSourceKind::Main, DURATION_MS);
    assert!(state.mushaf_player().is_active());

    let numbering = ikhlas_numbering();
    let range = |state: &mut UnifiedAudioState, from, to| {
        start_studio(
            state,
            AudioSourceKind::Main,
            (112, from, to),
            Some(Arc::clone(&numbering)),
        )
    };
    let _ = range(&mut state, 1, 2);
    // The opening seek lands.
    let _ = state.sync_position_ms_at(AudioSourceKind::Main, 100, Some(1_100), true);
    let tick = state.sync_position_ms_at(AudioSourceKind::Main, 5_950, Some(7_000), true);
    assert_eq!(seeks_to(&tick), Some(0));

    let _ = range(&mut state, 3, 4);
    let ended = state.on_track_ended_at(AudioSourceKind::Main, Some(12_000));
    assert_eq!(seeks_to(&ended), Some(6_000));
    assert!(resumes(&ended));
}

#[test]
fn starting_the_studio_on_a_finished_surah_keeps_its_seek_for_play() {
    let mut state = playing_main(&["a"]);
    let _ = state.on_track_ended(AudioSourceKind::Main);

    let started = start_studio(
        &mut state,
        AudioSourceKind::Main,
        (112, 3, 4),
        Some(ikhlas_numbering()),
    );
    assert_eq!(started.playback_state.status, PlaybackStatus::Paused);

    let play = state.dispatch_command(PlayerCommand::Play);
    assert!(resumes(&play));
    assert_eq!(loaded(&play), None);
    assert_eq!(play.playback_state.position_ms, 6_000);
}

#[test]
fn play_keeps_to_a_finished_surah_whose_range_still_awaits_timings() {
    let mut state = playing_main(&["a", "b"]);
    state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("timer");
    let _ = state.on_track_ended(AudioSourceKind::Main);
    let _ = start_studio(&mut state, AudioSourceKind::Main, (112, 3, 4), None);

    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("a", 0)));
    assert!(state.repeat_studio_snapshot().active);
}

// ── Repeat ──────────────────────────────────────────────────────────────────

#[test]
fn repeat_one_rewinds_the_loaded_track() {
    for source in [AudioSourceKind::Main, AudioSourceKind::Mushaf] {
        let mut state = UnifiedAudioState::new();
        let _ = state.load_queue(source, vec![track("a", source, 112)], 0, true);
        let _ = state.on_track_ready(source, DURATION_MS);
        let _ = state.dispatch_command(PlayerCommand::SetRepeatMode {
            mode: RepeatMode::One,
        });
        let _ = state.sync_position_ms(source, DURATION_MS);

        let ended = state.on_track_ended(source);
        let effects = coordinator_effects(&ended);
        assert!(
            matches!(
                effects.as_slice(),
                [
                    AudioEffect::SeekToMs { position_ms: 0, .. },
                    AudioEffect::Resume { .. },
                    AudioEffect::UpdateLockScreen { .. },
                ]
            ),
            "{source:?}: {effects:?}"
        );
        assert_eq!(ended.playback_state.status, PlaybackStatus::Playing);
        assert_eq!(ended.playback_state.position_ms, 0);
    }
}

#[test]
fn a_new_adhkar_session_does_not_inherit_the_last_repeat() {
    let dhikr = |id: &str| AdhkarItemSpec::new(track(id, AudioSourceKind::Adhkar, 1), 1);
    let mut state = UnifiedAudioState::new();
    let _ = state
        .start_adhkar_session("morning", "Morning", vec![dhikr("d1")], 0, true)
        .expect("session");
    let _ = state.dispatch_command(PlayerCommand::SetRepeatMode {
        mode: RepeatMode::One,
    });
    let _ = state.dispatch_command(PlayerCommand::Stop);

    let _ = state
        .start_adhkar_session(
            "morning",
            "Morning",
            vec![dhikr("d1"), dhikr("d2")],
            0,
            true,
        )
        .expect("session");
    let _ = state.on_track_ready(AudioSourceKind::Adhkar, DURATION_MS);
    let ended = state.on_track_ended(AudioSourceKind::Adhkar);
    assert_eq!(loaded(&ended), Some(("d2", 0)));
}

// ── Lock screen and audio session ───────────────────────────────────────────

#[test]
fn an_adhkar_title_finished_by_the_app_is_published_as_it_is() {
    let title_of = |track_title: &str| {
        let mut item = track("d4", AudioSourceKind::Adhkar, 1);
        item.title = track_title.to_owned();
        let mut state = UnifiedAudioState::new();
        let t = state
            .start_adhkar_session(
                "morning-adhkar",
                "أذكار الصباح",
                vec![AdhkarItemSpec::new(item, 1)],
                0,
                true,
            )
            .expect("session");
        t.lock_screen.expect("lock screen").title
    };
    assert_eq!(title_of("أذكار الصباح · 4 من 23"), "أذكار الصباح · 4 من 23");
    // A bare list title still gets its place in the queue.
    assert_eq!(title_of("أذكار الصباح"), "أذكار الصباح · 1 of 1");
}

#[test]
fn verse_audio_has_no_album() {
    let mut state = UnifiedAudioState::new();
    let t = state.mushaf_start(mushaf_config(1, 1), Some(timings(7)));
    assert_eq!(t.lock_screen.expect("lock screen").album, "");
}

#[test]
fn a_timer_or_word_clip_pause_of_verse_audio_reaches_the_lock_screen() {
    type Interrupt = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    let interrupts: [Interrupt; 2] = [
        |s| {
            s.set_sleep_timer(Some(SleepTimer::Minutes(1)))
                .expect("timer");
            s.on_sleep_timer_tick(60_000)
        },
        |s| {
            s.play_word(VerseKey { surah: 1, ayah: 1 }, 1, None)
                .expect("word")
        },
    ];
    for interrupt in interrupts {
        let mut state = UnifiedAudioState::new();
        let _ = state.mushaf_start(mushaf_config(2, 1), Some(timings(7)));

        let t = interrupt(&mut state);
        let metadata = published(&t).expect("lock screen update");
        assert_eq!(metadata.source, AudioSourceKind::Mushaf);
        assert!(!metadata.is_playing);
        assert!(coordinator_effects(&t).into_iter().any(|e| matches!(
            e,
            AudioEffect::UpdateLockScreen { capabilities, .. } if capabilities.can_play
        )));
    }
}

#[test]
fn an_ambient_preview_asks_for_the_playback_session_once() {
    let configures = |t: &UnifiedAudioTransition| {
        t.effects.iter().any(|e| {
            matches!(
                e,
                UnifiedAudioEffect::ConfigureAudioSession {
                    mode: AudioSessionMode::Playback
                }
            )
        })
    };
    let mut state = UnifiedAudioState::new();
    let off = state.set_ambient(AmbientSoundId::Rain, 0.3, false);
    assert_eq!(off.session_mode, AudioSessionMode::Inactive);

    let first = state.set_ambient(AmbientSoundId::Rain, 0.3, true);
    assert_eq!(first.session_mode, AudioSessionMode::Playback);
    assert!(configures(&first));
    assert!(!configures(&state.set_ambient(
        AmbientSoundId::Rain,
        0.5,
        true
    )));

    let _ = state.set_mic_active(true);
    let muted = state.set_ambient(AmbientSoundId::Rain, 0.5, true);
    assert_eq!(muted.session_mode, AudioSessionMode::MicCapture);
}

#[test]
fn previous_restarts_the_first_surah() {
    let mut state = UnifiedAudioState::new();
    let _ = state.load_queue(AudioSourceKind::Main, main_tracks(&["a", "b"]), 0, true);
    let ready = state.on_track_ready(AudioSourceKind::Main, DURATION_MS);
    assert!(ready.capabilities.can_previous);
    assert!(ready.lock_screen.expect("lock screen").can_skip_previous);

    for position_ms in [0, 2_500] {
        let _ = state.sync_position_ms(AudioSourceKind::Main, position_ms);
        let previous = state.dispatch_command(PlayerCommand::SkipPrevious);
        assert_eq!(seeks_to(&previous), Some(0), "at {position_ms}");
        assert_eq!(previous.playback_state.queue_index, 0);
    }
}

#[test]
fn previous_on_a_finished_first_surah_leaves_it_to_be_played_again() {
    let mut state = playing_main(&["a", "b"]);
    state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("timer");
    let _ = state.on_track_ended(AudioSourceKind::Main);

    let previous = state.dispatch_command(PlayerCommand::SkipPrevious);
    assert_eq!(previous.playback_state.status, PlaybackStatus::Paused);
    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(play.playback_state.queue_index, 0);
}

// ── Load failures ───────────────────────────────────────────────────────────

#[test]
fn a_cue_that_cannot_load_stays_a_quiet_paused_cue() {
    for source in [AudioSourceKind::Main, AudioSourceKind::Adhkar] {
        let mut state = UnifiedAudioState::new();
        let _ = state.load_queue(source, vec![track("a", source, 112)], 0, false);

        let failed = state.on_load_failed(source, "offline".to_owned());
        assert!(failed.notices.is_empty(), "{source:?}");
        assert_eq!(failed.playback_state.status, PlaybackStatus::Paused);
        assert_eq!(failed.playback_state.error_message, None);
        assert!(coordinator_effects(&failed).contains(&&AudioEffect::Stop { source }));

        // The emptied player must be loaded again, and that load reports for itself.
        let play = state.dispatch_command(PlayerCommand::Play);
        assert_eq!(loaded(&play), Some(("a", 0)), "{source:?}");
        let failed = state.on_load_failed(source, "offline".to_owned());
        assert_eq!(failed.playback_state.status, PlaybackStatus::Error);
        assert_eq!(failed.notices.len(), 1);
    }
}

#[test]
fn a_paused_stream_that_drops_keeps_its_place() {
    let mut state = playing_main(&["a"]);
    let _ = state.sync_position_ms(AudioSourceKind::Main, 8_000);
    let _ = state.dispatch_command(PlayerCommand::Pause);

    let failed = state.on_load_failed(AudioSourceKind::Main, "lost".to_owned());
    assert!(failed.notices.is_empty());
    let emptied = state.sync_position_ms(AudioSourceKind::Main, 0);
    assert_eq!(emptied.playback_state.position_ms, 8_000);
    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("a", 8_000)));
}

// ── Mushaf timings and notices ──────────────────────────────────────────────

#[test]
fn late_timings_do_not_load_over_the_source_that_took_over() {
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(mushaf_config(113, 1), None);
    let dhikr = AdhkarItemSpec::new(track("d1", AudioSourceKind::Adhkar, 1), 1);
    let _ = state
        .start_adhkar_session("morning", "Morning", vec![dhikr], 0, true)
        .expect("session");

    let late = state.mushaf_provide_timestamps("hafs-1", 113, timings(5));
    assert_eq!(late.active_channel, AudioChannel::Adhkar);
    assert!(!loads_surah_audio(&late), "{:?}", late.effects);
    let vote = state.mushaf_complete_timing_vote("hafs-1", TimingSetClass::Hafs);
    assert!(vote.effects.is_empty(), "{:?}", vote.effects);

    let resumed = state.mushaf_resume();
    assert_eq!(resumed.active_channel, AudioChannel::Mushaf);
    assert!(fetches_timings(&resumed));
    let provided = state.mushaf_provide_timestamps("hafs-1", 113, timings(5));
    assert!(loads_surah_audio(&provided));
}

#[test]
fn entering_an_untracked_surah_with_cached_timings_says_so() {
    let untracked = |t: &UnifiedAudioTransition| {
        t.notices
            .iter()
            .filter(|n| n.kind == AudioNoticeKind::MushafUntrackedSurah)
            .map(|n| n.surah)
            .collect::<Vec<_>>()
    };
    type Step = fn(&mut UnifiedAudioState) -> UnifiedAudioTransition;
    // (start surah, start ayah, the step that crosses into the other surah, that surah)
    let steps: [(u16, u16, Step, u16); 2] = [
        (
            112,
            1,
            |s| s.mushaf_on_surah_ended_with_lookup(|_, _| Some(untrackable_timings())),
            113,
        ),
        (
            112,
            4,
            |s| s.mushaf_next_verse_with_lookup(|_, _| Some(untrackable_timings())),
            113,
        ),
    ];
    for (surah, ayah, step, entered) in steps {
        let mut state = UnifiedAudioState::new();
        let _ = state.mushaf_start(
            shubah_config(surah, ayah),
            Some(timings(if surah == 112 { 4 } else { 5 })),
        );
        let t = step(&mut state);
        assert_eq!(
            t.mushaf_state.current_surah, entered,
            "{:?}",
            t.mushaf_state
        );
        assert_eq!(untracked(&t), vec![Some(entered)], "from {surah}:{ayah}");
    }

    // A range that loops back into the earlier surah gets there on a position tick.
    let mut config = shubah_config(113, 1);
    config.range_start = Some(MushafVerseEndpoint {
        surah: 112,
        ayah: 1,
    });
    config.range_end = Some(MushafVerseEndpoint {
        surah: 113,
        ayah: 1,
    });
    config.range_repeat = 2;
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(config, Some(timings(5)));
    let _ = state.on_track_ready(AudioSourceKind::Mushaf, 25_000);
    let _ = state.mushaf_tick_with_lookup(100, |_, _| None);
    let t = state.mushaf_tick_with_lookup(4_990, |_, _| Some(untrackable_timings()));
    assert_eq!(t.mushaf_state.current_surah, 112);
    assert_eq!(untracked(&t), vec![Some(112)]);
}

// ── Clearing the cache ──────────────────────────────────────────────────────

#[test]
fn resetting_playback_settings_reaches_the_main_player_whatever_is_active() {
    type Before = fn(&mut UnifiedAudioState);
    let befores: [(&str, Before); 3] = [
        ("main active", |_| {}),
        ("nothing active", |s| {
            let _ = s.dispatch_command(PlayerCommand::Stop);
            let _ = s.queue_clear(AudioSourceKind::Main);
        }),
        ("mushaf active", |s| {
            let _ = s.mushaf_start(mushaf_config(112, 1), Some(timings(4)));
        }),
    ];
    for (name, before) in befores {
        let mut state = playing_main(&["a"]);
        let _ = state.dispatch_command(PlayerCommand::SetRate { rate: 2.0 });
        let _ = state.dispatch_command(PlayerCommand::SetRepeatMode {
            mode: RepeatMode::One,
        });
        state
            .set_sleep_timer(Some(SleepTimer::Minutes(30)))
            .expect("timer");
        before(&mut state);

        let reset = state.reset_playback_settings();
        assert_eq!(reset.sleep_timer, None, "{name}");

        let load = state.load_queue(AudioSourceKind::Main, main_tracks(&["b"]), 0, true);
        assert_eq!(load.playback_state.repeat_mode, RepeatMode::Off, "{name}");
        assert_eq!(load.playback_state.playback_rate, 1.0, "{name}");
    }
}

#[test]
fn resetting_playback_settings_slows_a_playing_surah_and_ends_its_studio() {
    let mut state = playing_main(&["a"]);
    let _ = state.dispatch_command(PlayerCommand::SetRate { rate: 2.0 });
    let _ = start_studio(&mut state, AudioSourceKind::Main, (112, 1, 2), None);

    let reset = state.reset_playback_settings();
    assert!(
        coordinator_effects(&reset).contains(&&AudioEffect::SetPlaybackRate {
            source: AudioSourceKind::Main,
            rate: 1.0,
        })
    );
    assert!(!state.repeat_studio_snapshot().active);
    assert_eq!(reset.playback_state.repeat_mode, RepeatMode::Off);
}
