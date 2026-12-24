// @ai-generated
//! Scrubbing verse audio from the lock screen, Previous on a surah's first verse, and removing
//! the track the Repeat Studio is on.
#![deny(clippy::unwrap_used)]

use bayaan_audio::{
    AudioChannel, AudioEffect, MushafAyahTiming, MushafPlaybackConfig, MushafPlayerEffect,
    MushafVerseEndpoint, RepeatStudioConfig, UnifiedAudioEffect, UnifiedAudioState,
    UnifiedAudioTransition,
};
use bayaan_models::{AudioSourceKind, AudioTrack, PlayerCommand, RepeatMode, RewayahId};

const DURATION_MS: u64 = 34_000;

/// Start of `ayah`: six verses of five seconds after a four second intro.
const fn start_of(ayah: u16) -> u64 {
    4_000 + (ayah as u64 - 1) * 5_000
}

fn timings() -> Vec<MushafAyahTiming> {
    (1..=6u16)
        .map(|ayah| MushafAyahTiming {
            ayah,
            start_ms: start_of(ayah),
            end_ms: start_of(ayah) + 5_000,
        })
        .collect()
}

fn config(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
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

fn ranged(from: u16, to: u16) -> MushafPlaybackConfig {
    let mut c = config(2, from);
    c.range_start = Some(MushafVerseEndpoint {
        surah: 2,
        ayah: from,
    });
    c.range_end = Some(MushafVerseEndpoint { surah: 2, ayah: to });
    c.range_repeat = 0;
    c
}

/// Verse audio playing, with its start seek landed.
fn playing(config: MushafPlaybackConfig) -> UnifiedAudioState {
    let start = start_of(config.start_ayah);
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(config, Some(timings()));
    let _ = tick(&mut state, start + 50);
    let _ = tick(&mut state, start + 100);
    state
}

fn tick(state: &mut UnifiedAudioState, position_ms: u64) -> UnifiedAudioTransition {
    state.mushaf_tick_with_lookup(position_ms, |_, _| None)
}

fn seek(state: &mut UnifiedAudioState, position_ms: u64) -> UnifiedAudioTransition {
    state.dispatch_command(PlayerCommand::SeekTo { position_ms })
}

fn previous(state: &mut UnifiedAudioState) -> UnifiedAudioTransition {
    state.dispatch_command_with_lookup(PlayerCommand::SkipPrevious, |_, _| Some(timings()))
}

fn mushaf_effects(t: &UnifiedAudioTransition) -> Vec<&MushafPlayerEffect> {
    t.effects
        .iter()
        .filter_map(|e| match e {
            UnifiedAudioEffect::MushafPlayer(effect) => Some(effect),
            _ => None,
        })
        .collect()
}

fn seeks(t: &UnifiedAudioTransition) -> Vec<u64> {
    mushaf_effects(t)
        .into_iter()
        .filter_map(|e| match e {
            MushafPlayerEffect::SeekToMs { position_ms, .. } => Some(*position_ms),
            _ => None,
        })
        .collect()
}

fn verses(t: &UnifiedAudioTransition) -> Vec<u16> {
    mushaf_effects(t)
        .into_iter()
        .filter_map(|e| match e {
            MushafPlayerEffect::EmitAyah { ayah, .. } => Some(*ayah),
            _ => None,
        })
        .collect()
}

fn intros(t: &UnifiedAudioTransition) -> Vec<u16> {
    mushaf_effects(t)
        .into_iter()
        .filter_map(|e| match e {
            MushafPlayerEffect::EmitBasmalaIntro { surah } => Some(*surah),
            _ => None,
        })
        .collect()
}

fn published_position(t: &UnifiedAudioTransition) -> Option<(u64, &str)> {
    t.effects.iter().find_map(|e| match e {
        UnifiedAudioEffect::Coordinator(AudioEffect::UpdateLockScreen { metadata, .. }) => {
            Some((metadata.position_ms, metadata.title.as_str()))
        }
        _ => None,
    })
}

#[test]
fn verse_audio_can_be_scrubbed_once_its_surah_is_loaded() {
    let mut state = UnifiedAudioState::new();
    let loading = state.mushaf_start(config(2, 1), None);
    assert!(!loading.capabilities.can_seek);
    assert!(mushaf_effects(&seek(&mut state, 20_000)).is_empty());

    let loaded = state.mushaf_provide_timestamps("hafs-1", 2, timings());
    assert!(loaded.capabilities.can_seek);
}

#[test]
fn a_scrub_moves_the_verse_and_the_lock_screen() {
    let mut state = playing(config(2, 1));

    let t = seek(&mut state, 20_000);

    assert_eq!(seeks(&t), [20_000]);
    assert_eq!(verses(&t), [4]);
    assert_eq!(t.mushaf_state.current_ayah, 4);
    assert_eq!(t.mushaf_state.position_ms, 20_000);
    assert_eq!(
        published_position(&t),
        Some((20_000, "Al-Baqarah \u{b7} 2:4"))
    );
}

#[test]
fn a_scrub_stops_at_the_end_of_the_file() {
    let mut state = playing(config(2, 1));

    assert_eq!(seeks(&seek(&mut state, 900_000)), [DURATION_MS]);
}

#[test]
fn a_position_from_before_the_scrub_is_ignored() {
    for (from, to, verse) in [(1, 20_000, 4), (5, 5_000, 1)] {
        let mut state = playing(config(2, from));
        let _ = seek(&mut state, to);

        let stale = tick(&mut state, start_of(from) + 150);

        assert!(mushaf_effects(&stale).is_empty());
        assert_eq!(stale.mushaf_state.current_ayah, verse);
        assert_eq!(stale.mushaf_state.position_ms, to);
    }
}

#[test]
fn a_scrub_keeps_each_verse_repeating_from_the_verse_reached() {
    for (from, to, verse) in [(1, 20_000, 4), (5, 5_000, 1)] {
        let mut c = config(2, from);
        c.verse_repeat = 0;
        let mut state = playing(c);
        let _ = seek(&mut state, to);

        for position in [to + 50, to + 100] {
            assert!(mushaf_effects(&tick(&mut state, position)).is_empty());
        }

        let end = tick(&mut state, start_of(verse) + 4_950);
        assert_eq!(seeks(&end), [start_of(verse)]);
    }
}

#[test]
fn a_scrub_into_the_last_moment_of_a_verse_does_not_end_it() {
    let mut c = config(2, 1);
    c.verse_repeat = 0;
    let mut state = playing(c);
    let target = start_of(5) - 30;
    let _ = seek(&mut state, target);

    for position in [target + 5, target + 10, target + 20] {
        assert!(mushaf_effects(&tick(&mut state, position)).is_empty());
    }
    let next = tick(&mut state, start_of(5) + 50);

    assert!(seeks(&next).is_empty());
    assert_eq!(verses(&next), [5]);
}

#[test]
fn verses_are_followed_at_once_after_a_scrub_close_to_a_verse_end() {
    let mut state = playing(config(2, 1));
    let target = start_of(5) - 300;
    let _ = seek(&mut state, target);
    let _ = tick(&mut state, target + 150);
    let _ = tick(&mut state, target + 250);

    let next = tick(&mut state, start_of(5) + 50);

    assert_eq!(verses(&next), [5]);
}

#[test]
fn a_scrub_past_the_range_plays_that_verse_before_the_range_starts_over() {
    let mut state = playing(ranged(2, 3));

    let t = seek(&mut state, start_of(5) + 1_000);
    assert_eq!(seeks(&t), [start_of(5) + 1_000]);
    assert_eq!(t.mushaf_state.range_play_count, 1);
    for position in [start_of(5) + 1_050, start_of(5) + 1_100] {
        assert!(mushaf_effects(&tick(&mut state, position)).is_empty());
    }

    let end = tick(&mut state, start_of(5) + 4_950);
    assert_eq!(seeks(&end), [start_of(2)]);
}

#[test]
fn a_scrub_before_the_range_plays_on_into_it() {
    let mut state = playing(ranged(2, 3));
    let _ = seek(&mut state, start_of(1) + 1_000);
    let _ = tick(&mut state, start_of(1) + 1_050);
    let _ = tick(&mut state, start_of(1) + 1_100);

    assert!(mushaf_effects(&tick(&mut state, start_of(1) + 4_950)).is_empty());
    let next = tick(&mut state, start_of(2) + 50);

    assert!(seeks(&next).is_empty());
    assert_eq!(verses(&next), [2]);
}

#[test]
fn a_scrub_into_the_intro_names_no_verse() {
    let mut state = playing(config(2, 3));

    let t = seek(&mut state, 1_000);
    assert_eq!(seeks(&t), [1_000]);
    assert_eq!(intros(&t), [2]);
    assert!(verses(&t).is_empty());
    assert!(t.mushaf_state.in_basmala_intro);
    assert_eq!(t.mushaf_state.current_ayah, 1);
    for position in [1_050, 1_100] {
        assert!(mushaf_effects(&tick(&mut state, position)).is_empty());
    }
    assert_eq!(intros(&tick(&mut state, start_of(1) + 50)), [0]);

    let _ = seek(&mut state, 1_000);
    let out = seek(&mut state, start_of(2) + 10);
    assert_eq!(intros(&out), [0]);
    assert_eq!(verses(&out), [2]);
}

#[test]
fn a_surah_without_verse_tracking_can_be_scrubbed() {
    let mut c = config(2, 1);
    c.reciter_rewayah_name = Some("Shu'bah A'n Assem".to_owned());
    let untrackable = [1u16, 2, 4]
        .into_iter()
        .zip(0u64..)
        .map(|(ayah, i)| MushafAyahTiming {
            ayah,
            start_ms: i * 5_000,
            end_ms: (i + 1) * 5_000,
        })
        .collect();
    let mut state = UnifiedAudioState::new();
    let _ = state.mushaf_start(c, Some(untrackable));

    let t = seek(&mut state, 7_000);
    assert!(t.capabilities.can_seek);
    assert_eq!(seeks(&t), [7_000]);
    assert!(verses(&t).is_empty());

    assert_eq!(tick(&mut state, 100).mushaf_state.position_ms, 7_000);
    assert_eq!(tick(&mut state, 7_050).mushaf_state.position_ms, 7_050);
}

#[test]
fn a_scrub_while_paused_stays_paused() {
    let mut state = playing(config(2, 1));
    let _ = state.mushaf_pause();

    let t = seek(&mut state, 20_000);

    assert_eq!(seeks(&t), [20_000]);
    assert!(t.mushaf_state.paused);
    assert!(!mushaf_effects(&t).contains(&&MushafPlayerEffect::ResumePlayer));
}

#[test]
fn previous_on_a_surahs_first_verse_does_nothing() {
    let mut across_surahs = ranged(1, 3);
    across_surahs.range_start = Some(MushafVerseEndpoint { surah: 1, ayah: 1 });
    for c in [config(2, 1), config(1, 1), across_surahs] {
        let surah = c.surah;
        let mut state = playing(c);

        let t = previous(&mut state);

        assert!(mushaf_effects(&t).is_empty());
        assert_eq!(t.mushaf_state.current_surah, surah);
        assert_eq!(t.mushaf_state.current_ayah, 1);
    }
}

#[test]
fn previous_on_a_first_verse_keeps_its_repeat_count() {
    let mut c = config(2, 1);
    c.verse_repeat = 3;
    let mut state = playing(c);
    let _ = tick(&mut state, start_of(1) + 4_950);

    let t = previous(&mut state);

    assert_eq!(t.mushaf_state.verse_play_count, 2);
}

fn track(id: &str) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source: AudioSourceKind::Main,
        title: "Al-Ikhlas".to_owned(),
        subtitle: "Hafs".to_owned(),
        artist: "Alafasy".to_owned(),
        url: format!("https://cdn.example/{id}.mp3"),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(12_000),
        surah: Some(112),
        ayah: None,
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: Some("hafs-1".to_owned()),
    }
}

/// The studio repeating the middle of three tracks.
fn studio_on_the_second_track() -> UnifiedAudioState {
    let mut state = UnifiedAudioState::new();
    let tracks = vec![track("a"), track("b"), track("c")];
    let _ = state.load_queue(AudioSourceKind::Main, tracks, 1, true);
    assert_eq!(state.active_channel(), AudioChannel::Main);
    let config = RepeatStudioConfig {
        source: AudioSourceKind::Main,
        surah: 112,
        from_ayah: 1,
        to_ayah: 2,
        verse_repeat_count: 1,
        range_repeat_count: 0,
        mushaf_rewayah: RewayahId::Hafs,
        units: None,
    };
    assert!(state.start_repeat_studio(config, None, false, None).is_ok());
    state
}

fn repeat_mode(state: &UnifiedAudioState) -> Option<RepeatMode> {
    state.queue_for(AudioSourceKind::Main).map(|(_, mode)| mode)
}

#[test]
fn removing_the_studios_track_ends_the_studio() {
    let mut state = studio_on_the_second_track();

    let _ = state.queue_remove(AudioSourceKind::Main, 1);

    assert!(!state.repeat_studio_snapshot().active);
    assert_eq!(repeat_mode(&state), Some(RepeatMode::Off));
}

#[test]
fn removing_another_track_leaves_the_studio_running() {
    let mut state = studio_on_the_second_track();

    // Once the first is gone the studio's track is at index 0.
    for (source, index) in [
        (AudioSourceKind::Main, 0),
        (AudioSourceKind::Main, 1),
        (AudioSourceKind::Main, 7),
        (AudioSourceKind::Mushaf, 0),
    ] {
        let _ = state.queue_remove(source, index);
        assert!(state.repeat_studio_snapshot().active);
    }
    assert_eq!(repeat_mode(&state), Some(RepeatMode::AyahRange));
}
