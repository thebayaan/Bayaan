// @ai-generated
//! What Play, Pause, Next and Previous do when the native player has nothing left to resume, and
//! on a paused main player.
#![deny(clippy::unwrap_used)]

use std::sync::Arc;

use bayaan_audio::{
    AdhkarItemSpec, AudioChannel, AudioEffect, RawAyahTimestamp, RepeatStudioConfig,
    RewayahVerseMapService, SleepTimer, TimingNumbering, TimingNumberingMode, UnifiedAudioEffect,
    UnifiedAudioState, UnifiedAudioTransition,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, PlaybackStatus, PlayerCommand, RepeatMode, RewayahId,
};

const DURATION_MS: u64 = 60_000;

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

/// `source` playing item `start` of `ids`.
fn playing(source: AudioSourceKind, ids: &[&str], start: u32) -> UnifiedAudioState {
    let mut state = UnifiedAudioState::new();
    let tracks = ids
        .iter()
        .zip(112u16..)
        .map(|(id, surah)| track(id, source, surah))
        .collect();
    let _ = state.load_queue(source, tracks, start, true);
    let _ = state.on_track_ready(source, DURATION_MS);
    state
}

fn playing_main(ids: &[&str], start: u32) -> UnifiedAudioState {
    playing(AudioSourceKind::Main, ids, start)
}

/// `(track id, start position)` of the `LoadAndPlay` in `t`, if there is one.
fn loaded(t: &UnifiedAudioTransition) -> Option<(&str, u64)> {
    t.effects.iter().find_map(|e| match e {
        UnifiedAudioEffect::Coordinator(AudioEffect::LoadAndPlay {
            track,
            start_position_ms,
            ..
        }) => Some((track.id.as_str(), *start_position_ms)),
        _ => None,
    })
}

fn resumes(t: &UnifiedAudioTransition) -> bool {
    t.effects.iter().any(|e| {
        matches!(
            e,
            UnifiedAudioEffect::Coordinator(AudioEffect::Resume { .. })
        )
    })
}

#[test]
fn play_after_the_end_of_surah_timer_goes_on_to_the_next_surah() {
    let mut state = playing_main(&["a", "b"], 0);
    state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("timer");
    let ended = state.on_track_ended(AudioSourceKind::Main);
    assert_eq!(ended.playback_state.status, PlaybackStatus::Ended);
    assert_eq!(loaded(&ended), None);

    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("b", 0)));
    assert!(!resumes(&play));
}

#[test]
fn play_after_repeat_studio_reaches_the_end_of_the_file_loads_the_next_surah() {
    let raw: Vec<RawAyahTimestamp> = (1..=4u16)
        .map(|ayah| RawAyahTimestamp {
            surah_number: 112,
            ayah_number: ayah,
            timestamp_from_ms: u64::from(ayah - 1) * 15_000,
            timestamp_to_ms: u64::from(ayah) * 15_000,
            duration_ms: 15_000,
        })
        .collect();
    let numbering = Arc::new(TimingNumbering::create(
        112,
        TimingNumberingMode::Hafs,
        None,
        "",
        &raw,
        &RewayahVerseMapService::new(),
    ));
    for sleep_timer in [false, true] {
        let mut state = playing_main(&["a", "b"], 0);
        state
            .start_repeat_studio(
                RepeatStudioConfig {
                    source: AudioSourceKind::Main,
                    surah: 112,
                    from_ayah: 4,
                    to_ayah: 4,
                    verse_repeat_count: 1,
                    range_repeat_count: 1,
                    mushaf_rewayah: RewayahId::Hafs,
                    units: None,
                },
                Some(Arc::clone(&numbering)),
                true,
                Some(1_000),
            )
            .expect("studio");
        if sleep_timer {
            state
                .set_sleep_timer(Some(SleepTimer::EndOfSurah))
                .expect("timer");
        }
        let ended = state.on_track_ended_at(AudioSourceKind::Main, Some(20_000));
        assert!(!state.repeat_studio_snapshot().active);
        assert_eq!(ended.playback_state.status, PlaybackStatus::Ended);
        assert_eq!(ended.playback_state.position_ms, 0);
        assert_eq!(ended.playback_state.repeat_mode, RepeatMode::Off);

        let play = state.dispatch_command(PlayerCommand::Play);
        assert_eq!(loaded(&play), Some(("b", 0)), "sleep timer: {sleep_timer}");
    }
}

// @ai-start
#[test]
fn the_end_of_surah_timer_lets_adhkar_play_on() {
    let mut state = UnifiedAudioState::new();
    let items = vec![
        AdhkarItemSpec::new(track("d1", AudioSourceKind::Adhkar, 1), 3),
        AdhkarItemSpec::new(track("d2", AudioSourceKind::Adhkar, 2), 1),
    ];
    let _ = state
        .start_adhkar_session("morning", "Morning", items, 0, true)
        .expect("session");
    let _ = state.on_track_ready(AudioSourceKind::Adhkar, DURATION_MS);
    state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("timer");
    // A dhikr is not a surah: the timer stays armed for the recitation.
    let ended = state.on_track_ended(AudioSourceKind::Adhkar);
    // The first of its three recitations is followed by the second.
    assert_eq!(loaded(&ended), Some(("d1", 0)));
    assert!(ended.sleep_timer.is_some());
}
// @ai-end

#[test]
fn play_after_a_failure_loads_the_track_where_it_was_left() {
    for source in [
        AudioSourceKind::Main,
        AudioSourceKind::Mushaf,
        AudioSourceKind::Adhkar,
    ] {
        let mut state = playing(source, &["a", "b"], 0);
        let _ = state.sync_position_ms(source, 30_000);
        let failed = state.on_load_failed(source, "offline".to_owned());
        assert_eq!(failed.playback_state.status, PlaybackStatus::Error);
        // The emptied native player reports 0, and a sleep timer or an unplug may pause it.
        let _ = state.sync_position_ms(source, 0);
        let paused = state.dispatch_command(PlayerCommand::Pause);
        assert_eq!(paused.playback_state.status, PlaybackStatus::Error);

        let play = state.dispatch_command(PlayerCommand::Play);
        assert_eq!(loaded(&play), Some(("a", 30_000)), "{source:?}");
        assert!(!resumes(&play));
        assert_eq!(play.playback_state.status, PlaybackStatus::Loading);
        assert_eq!(play.playback_state.error_message, None);
    }
}

#[test]
fn play_after_the_queue_finished_starts_it_again() {
    let mut state = playing_main(&["a", "b"], 1);
    let ended = state.on_track_ended(AudioSourceKind::Main);
    assert_eq!(ended.playback_state.status, PlaybackStatus::Ended);

    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("a", 0)));
    assert_eq!(play.playback_state.queue_index, 0);
}

#[test]
fn play_after_a_finished_track_keeps_to_it_with_repeat_one() {
    let mut state = playing_main(&["a", "b"], 0);
    state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("timer");
    let _ = state.dispatch_command(PlayerCommand::SetRepeatMode {
        mode: RepeatMode::One,
    });
    let _ = state.on_track_ended(AudioSourceKind::Main);
    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("a", 0)));
}

#[test]
fn a_finished_queue_is_still_finished_after_verse_audio_failed() {
    let mut state = playing_main(&["a", "b"], 1);
    let _ = state.on_track_ended(AudioSourceKind::Main);
    let _ = state.load_queue(
        AudioSourceKind::Mushaf,
        vec![track("m", AudioSourceKind::Mushaf, 2)],
        0,
        true,
    );
    let failed = state.on_load_failed(AudioSourceKind::Mushaf, "offline".to_owned());
    assert_eq!(failed.active_channel, AudioChannel::Main);

    let play = state.dispatch_command(PlayerCommand::Play);
    assert_eq!(loaded(&play), Some(("a", 0)));
}

#[test]
fn a_pause_after_the_end_does_not_undo_it() {
    for source in [
        AudioSourceKind::Main,
        AudioSourceKind::Mushaf,
        AudioSourceKind::Adhkar,
    ] {
        let mut state = playing(source, &["a"], 0);
        state
            .set_sleep_timer(Some(SleepTimer::Minutes(1)))
            .expect("timer");
        let _ = state.on_track_ended(source);
        let expired = state.on_sleep_timer_tick(60_000);
        assert_eq!(
            expired.playback_state.status,
            PlaybackStatus::Ended,
            "{source:?}"
        );
        let play = state.dispatch_command(PlayerCommand::Play);
        assert_eq!(loaded(&play), Some(("a", 0)), "{source:?}");
    }
}

#[test]
fn previous_after_the_queue_finished_plays_the_surah_before_the_last() {
    let mut state = playing_main(&["a", "b"], 1);
    let _ = state.sync_position_ms(AudioSourceKind::Main, 59_900);
    let _ = state.on_track_ended(AudioSourceKind::Main);
    let late_tick = state.sync_position_ms(AudioSourceKind::Main, 59_950);
    assert_eq!(late_tick.playback_state.position_ms, 0);

    let previous = state.dispatch_command(PlayerCommand::SkipPrevious);
    assert_eq!(loaded(&previous), Some(("a", 0)));
}

#[test]
fn next_and_previous_start_a_paused_main_player() {
    for (command, start, expected) in [
        (PlayerCommand::SkipNext, 0, "b"),
        (PlayerCommand::SkipPrevious, 1, "a"),
    ] {
        let mut state = playing_main(&["a", "b"], start);
        let _ = state.dispatch_command(PlayerCommand::Pause);
        let skipped = state.dispatch_command(command);
        assert_eq!(loaded(&skipped), Some((expected, 0)));
        assert_eq!(skipped.playback_state.status, PlaybackStatus::Loading);
    }
}

#[test]
fn next_and_previous_leave_paused_verse_audio_paused() {
    let mut state = playing(AudioSourceKind::Mushaf, &["a", "b"], 0);
    let _ = state.dispatch_command(PlayerCommand::Pause);
    let skipped = state.dispatch_command(PlayerCommand::SkipNext);
    assert_eq!(loaded(&skipped), None);
    assert_eq!(skipped.playback_state.status, PlaybackStatus::Paused);
}

#[test]
fn a_skip_stops_the_microphone_only_when_it_starts_playback() {
    let mut state = playing_main(&["a", "b"], 0);
    let _ = state.set_mic_active(true);

    // Nothing comes before the first surah.
    let previous = state.dispatch_command(PlayerCommand::SkipPrevious);
    assert!(previous.mic_active);

    let next = state.dispatch_command(PlayerCommand::SkipNext);
    assert_eq!(loaded(&next), Some(("b", 0)));
    assert!(!next.mic_active);
    assert_eq!(next.active_channel, AudioChannel::Main);
    assert!(
        next.effects
            .iter()
            .any(|e| matches!(e, UnifiedAudioEffect::StopRecitation { .. }))
    );
}

#[test]
fn next_restarts_a_lone_surah_only_with_repeat_all() {
    let mut state = playing_main(&["a"], 0);
    let _ = state.sync_position_ms(AudioSourceKind::Main, 30_000);
    let off = state.dispatch_command(PlayerCommand::SkipNext);
    assert!(!off.capabilities.can_next);
    assert_eq!(loaded(&off), None);

    let all = state.dispatch_command(PlayerCommand::SetRepeatMode {
        mode: RepeatMode::All,
    });
    assert!(all.capabilities.can_next);
    let next = state.dispatch_command(PlayerCommand::SkipNext);
    assert_eq!(loaded(&next), Some(("a", 0)));
}

#[test]
fn stopping_or_releasing_adhkar_ends_its_session() {
    let commands = [
        PlayerCommand::Stop,
        PlayerCommand::ReleaseSource {
            source: AudioSourceKind::Adhkar,
        },
    ];
    for command in commands {
        let mut state = playing(AudioSourceKind::Adhkar, &["a", "b"], 0);
        assert!(state.coordinator().adhkar_session().is_some());
        let _ = state.dispatch_command(command);
        assert!(state.coordinator().adhkar_session().is_none());
    }
}

#[test]
fn main_playback_state_describes_the_surah_while_adhkar_plays() {
    let mut state = playing_main(&["a", "b", "c"], 2);
    let _ = state.sync_position_ms(AudioSourceKind::Main, 7_000);
    let _ = state.load_queue(
        AudioSourceKind::Adhkar,
        vec![track("dhikr", AudioSourceKind::Adhkar, 1)],
        0,
        true,
    );
    assert_eq!(
        state.playback_state().active_source,
        Some(AudioSourceKind::Adhkar)
    );

    let main = state.coordinator().main_playback_state();
    assert_eq!(main.active_source, Some(AudioSourceKind::Main));
    assert_eq!(main.current_track.map(|t| t.id).as_deref(), Some("c"));
    assert_eq!((main.queue_index, main.queue_len), (2, 3));
    assert_eq!(main.position_ms, 7_000);
    assert_eq!(main.status, PlaybackStatus::Paused);
}
