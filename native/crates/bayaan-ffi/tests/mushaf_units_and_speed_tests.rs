// @ai-generated
//! Verse-unit playback and repeat, the shown mushaf, the Mushaf speed and the playback settings
//! reset through `bayaan-ffi`.

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAudioChannel, FfiAudioEffect, FfiAudioUnitTarget,
    FfiMushafPlaybackRequest, FfiMushafPlayerEffect, FfiRepeatStudioRequest, FfiSleepTimerMode,
    FfiTimingNumberingMode, FfiUnifiedAudioEffect, FfiUnifiedAudioTransition,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, PlayerCommand, RepeatMode, RewayahId,
};

const WARSH: &str = "Warsh A'n Nafi'";
/// Al-Fatihah in `warsh-14`: entries 6 and 7 are Warsh 1:6 and 1:7, the two halves of Hafs 1:7.
const ENTRY_6_MS: u64 = 33_200;
const ENTRY_7_MS: u64 = 37_640;

struct TempDir(PathBuf);

impl TempDir {
    fn new(name: &str) -> Self {
        let path = std::env::temp_dir().join(format!("bayaan_units_{name}_{}", std::process::id()));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).expect("create temp dir");
        Self(path)
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// An engine holding the Warsh timings of Al-Fatihah and of the surahs that settle their
/// numbering.
fn warsh_engine(name: &str) -> (TempDir, std::sync::Arc<BayaanEngine>) {
    let dir = TempDir::new(name);
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(dir.0.join("bayaan_user.db").to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");
    let fixtures = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../bayaan-audio/tests/fixtures/timings/warsh-14");
    for surah in [1u16, 96, 99, 101, 106, 107] {
        let json =
            fs::read_to_string(fixtures.join(format!("{surah:03}.json"))).expect("read fixture");
        engine
            .timestamps_cache_surah_json("14".to_owned(), surah, json, "r2".to_owned())
            .expect("cache timings");
    }
    (dir, engine)
}

/// Warsh verse `ayah` of Al-Fatihah, a half of Hafs 1:7.
fn half(ayah: u16) -> FfiAudioUnitTarget {
    FfiAudioUnitTarget {
        rewayah: RewayahId::Warsh,
        surah: 1,
        ayah,
        hafs_first_ayah: 7,
        hafs_last_ayah: 7,
    }
}

/// A Warsh reciter on the Warsh mushaf from Hafs 1:7, as a host that knows no units asks.
fn request() -> FfiMushafPlaybackRequest {
    FfiMushafPlaybackRequest {
        rewayat_id: "14".to_owned(),
        reciter_name: "Qari".to_owned(),
        server_url: "https://cdn.example/14".to_owned(),
        surah: 1,
        start_ayah: 7,
        range_start_surah: Some(1),
        range_start_ayah: Some(7),
        range_end_surah: Some(1),
        range_end_ayah: Some(7),
        verse_repeat: 0,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some(WARSH.to_owned()),
        mushaf_rewayah: Some(RewayahId::Warsh),
        reciter_id: Some("qari".to_owned()),
        start_unit: None,
        range_start_unit: None,
        range_end_unit: None,
    }
}

/// `(entry, seek_ms, rate)` of the surah the transition loads.
fn loaded(t: &FfiUnifiedAudioTransition) -> Option<(u16, u64, f32)> {
    t.effects.iter().find_map(|e| match e {
        FfiUnifiedAudioEffect::MushafPlayer {
            effect:
                FfiMushafPlayerEffect::LoadSurahAudio {
                    ayah,
                    seek_ms,
                    rate,
                    ..
                },
        } => Some((*ayah, *seek_ms, *rate)),
        _ => None,
    })
}

fn mushaf_seek(t: &FfiUnifiedAudioTransition) -> Option<u64> {
    t.effects.iter().find_map(|e| match e {
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::SeekToMs { position_ms, .. },
        } => Some(*position_ms),
        _ => None,
    })
}

fn updates_lock_screen(t: &FfiUnifiedAudioTransition) -> bool {
    t.effects.iter().any(|e| {
        matches!(
            e,
            FfiUnifiedAudioEffect::Coordinator {
                effect: FfiAudioEffect::UpdateLockScreen { .. }
            }
        )
    })
}

/// Plays on until Mushaf seeks, from inside the entry that starts at `from_ms`.
fn loop_back(engine: &BayaanEngine, from_ms: u64, end_ms: u64) -> Option<u64> {
    for _ in 0..10 {
        engine.mushaf_player_tick(from_ms + 100).expect("tick");
    }
    mushaf_seek(&engine.mushaf_player_tick(end_ms - 40).expect("tick"))
}

fn play_main(engine: &BayaanEngine) {
    let track = AudioTrack {
        id: "t1".to_owned(),
        source: AudioSourceKind::Main,
        title: "Al-Fatihah".to_owned(),
        subtitle: "Qari".to_owned(),
        artist: "Qari".to_owned(),
        url: "https://cdn.example/14/001.mp3".to_owned(),
        local_path: None,
        artwork_url: None,
        reciter_id: Some("qari".to_owned()),
        rewayah_id: Some("14".to_owned()),
        surah: Some(1),
        ayah: None,
        duration_ms: Some(45_300),
    };
    engine
        .audio_unified_dispatch(PlayerCommand::LoadQueue {
            source: AudioSourceKind::Main,
            tracks: vec![track],
            start_index: 0,
            auto_play: true,
        })
        .expect("load main queue");
}

#[test]
fn a_start_unit_starts_at_its_own_half_of_a_divided_verse() {
    let (_dir, engine) = warsh_engine("start_unit");
    let plain = engine.mushaf_player_start(request()).expect("start");
    assert_eq!(loaded(&plain), Some((6, ENTRY_6_MS, 1.0)));

    let unit = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            start_unit: Some(half(7)),
            ..request()
        })
        .expect("start at the unit");
    assert_eq!(loaded(&unit), Some((7, ENTRY_7_MS, 1.0)));
}

#[test]
fn one_half_of_a_divided_verse_plays_and_repeats_on_its_own() {
    let (_dir, engine) = warsh_engine("repeat_unit");
    let only = |ayah| FfiMushafPlaybackRequest {
        range_start_unit: Some(half(ayah)),
        range_end_unit: Some(half(ayah)),
        ..request()
    };

    let first = engine.mushaf_player_start(only(6)).expect("start 1:6");
    assert_eq!(loaded(&first), Some((6, ENTRY_6_MS, 1.0)));
    assert_eq!(loop_back(&engine, ENTRY_6_MS, ENTRY_7_MS), Some(ENTRY_6_MS));

    let second = engine.mushaf_player_start(only(7)).expect("start 1:7");
    assert_eq!(loaded(&second), Some((7, ENTRY_7_MS, 1.0)));
    assert_eq!(
        second.mushaf_state.current_verse_label.as_deref(),
        Some("1:7")
    );
    for _ in 0..10 {
        engine.mushaf_player_tick(ENTRY_7_MS + 100).expect("tick");
    }
    let ended = engine.mushaf_player_on_surah_ended().expect("surah ended");
    assert_eq!(mushaf_seek(&ended), Some(ENTRY_7_MS));
}

#[test]
fn one_unit_of_a_range_alone_leaves_the_hafs_range() {
    let (_dir, engine) = warsh_engine("lone_unit");
    for (first, last) in [(Some(half(7)), None), (None, Some(half(6)))] {
        let start = engine
            .mushaf_player_start(FfiMushafPlaybackRequest {
                range_start_unit: first,
                range_end_unit: last,
                ..request()
            })
            .expect("start");
        assert_eq!(loaded(&start), Some((6, ENTRY_6_MS, 1.0)));
        // Hafs 1:7 runs on into its second half.
        let next = engine.mushaf_player_next_verse().expect("next verse");
        assert_eq!(mushaf_seek(&next), Some(ENTRY_7_MS));
    }
}

#[test]
fn a_unit_outside_its_surah_is_refused() {
    let engine = BayaanEngine::in_memory().expect("engine");
    for unit in [
        FfiAudioUnitTarget {
            surah: 115,
            ..half(7)
        },
        FfiAudioUnitTarget {
            hafs_first_ayah: 0,
            ..half(7)
        },
        FfiAudioUnitTarget {
            hafs_last_ayah: 8,
            ..half(7)
        },
        FfiAudioUnitTarget {
            hafs_last_ayah: 6,
            ..half(7)
        },
        FfiAudioUnitTarget { ayah: 0, ..half(7) },
    ] {
        let refused = engine.mushaf_player_start(FfiMushafPlaybackRequest {
            start_unit: Some(unit),
            ..request()
        });
        assert!(
            matches!(
                refused,
                Err(BayaanError::InvalidSurah { .. }
                    | BayaanError::InvalidAyah { .. }
                    | BayaanError::InvalidArgument { .. })
            ),
            "{unit:?}: {refused:?}"
        );
    }
}

#[test]
fn repeat_studio_repeats_one_half_of_a_divided_verse() {
    let (_dir, engine) = warsh_engine("studio_unit");
    play_main(&engine);
    let studio = |first, last| FfiRepeatStudioRequest {
        source: AudioSourceKind::Main,
        surah: 1,
        from_ayah: 7,
        to_ayah: 7,
        verse_repeat_count: 0,
        range_repeat_count: 1,
        rewayat_id: Some("14".to_owned()),
        reciter_rewayah_name: Some(WARSH.to_owned()),
        mushaf_rewayah: Some(RewayahId::Warsh),
        raw_timings: Vec::new(),
        seek_to_start: true,
        range_start_unit: first,
        range_end_unit: last,
    };
    let seeks_to = |t: &FfiUnifiedAudioTransition| {
        t.effects.iter().find_map(|e| match e {
            FfiUnifiedAudioEffect::Coordinator {
                effect: FfiAudioEffect::SeekToMs { position_ms, .. },
            } => Some(*position_ms),
            _ => None,
        })
    };

    let lone = engine
        .audio_repeat_studio_start(studio(Some(half(7)), None))
        .expect("start with one unit");
    assert_eq!(seeks_to(&lone), Some(ENTRY_6_MS));

    let started = engine
        .audio_repeat_studio_start(studio(Some(half(7)), Some(half(7))))
        .expect("start unit studio");
    assert_eq!(seeks_to(&started), Some(ENTRY_7_MS));
    let snapshot = engine.audio_repeat_studio_snapshot().expect("snapshot");
    assert_eq!(snapshot.numbering_mode, FfiTimingNumberingMode::Riwayah);
    assert_eq!(snapshot.current_entry_ayah, 7);

    let started = engine
        .audio_repeat_studio_start(studio(Some(half(6)), Some(half(6))))
        .expect("start unit studio");
    assert_eq!(seeks_to(&started), Some(ENTRY_6_MS));
    engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, ENTRY_6_MS + 100, Some(100), true)
        .expect("tick at the start");
    let looped = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, ENTRY_7_MS - 40, Some(4_400), true)
        .expect("tick at the end");
    assert_eq!(seeks_to(&looped), Some(ENTRY_6_MS));
}

#[test]
fn switching_the_shown_mushaf_relabels_without_moving() {
    let (_dir, engine) = warsh_engine("displayed");
    let start = engine.mushaf_player_start(request()).expect("start");
    assert_eq!(
        start.mushaf_state.current_verse_label.as_deref(),
        Some("1:6")
    );

    let switched = engine
        .mushaf_player_set_displayed_rewayah(RewayahId::Hafs)
        .expect("switch mushaf");
    assert_eq!(
        switched.mushaf_state.current_verse_label.as_deref(),
        Some("1:7")
    );
    assert_eq!(switched.mushaf_state.current_ayah, 6);
    assert_eq!(
        switched.mushaf_state.position_ms,
        start.mushaf_state.position_ms
    );
    assert!(updates_lock_screen(&switched));
    assert_eq!(loaded(&switched), None);
    assert_eq!(mushaf_seek(&switched), None);

    // The main player's lock screen is left alone.
    play_main(&engine);
    let elsewhere = engine
        .mushaf_player_set_displayed_rewayah(RewayahId::Warsh)
        .expect("switch mushaf");
    assert_eq!(elsewhere.active_channel, FfiAudioChannel::Main);
    assert!(elsewhere.effects.is_empty(), "{:?}", elsewhere.effects);
}

#[test]
fn a_speed_set_while_idle_is_the_mushafs_next_and_not_the_main_players() {
    let (_dir, engine) = warsh_engine("idle_rate");
    play_main(&engine);
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 1.0);

    let set = engine.mushaf_player_set_rate(1.5).expect("set rate");
    assert!(set.effects.is_empty(), "{:?}", set.effects);
    assert_eq!(set.playback_state.playback_rate, 1.0);
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 1.5);

    let start = engine.mushaf_player_start(request()).expect("start");
    assert_eq!(loaded(&start).map(|l| l.2), Some(1.5));
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 1.5);

    // Once used, a later start takes the speed it asks for.
    let stopped = engine.mushaf_player_stop().expect("stop");
    assert_eq!(stopped.playback_state.playback_rate, 1.0);
    let again = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rate: 0.75,
            ..request()
        })
        .expect("start again");
    assert_eq!(loaded(&again).map(|l| l.2), Some(0.75));

    engine.mushaf_player_stop().expect("stop");
    engine.mushaf_player_set_rate(9.0).expect("set rate");
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 2.0);
}

#[test]
fn resetting_playback_settings_works_with_nothing_active_and_keeps_the_mushaf_speed() {
    let engine = BayaanEngine::in_memory().expect("engine");
    play_main(&engine);
    engine
        .audio_unified_dispatch(PlayerCommand::SetRate { rate: 2.0 })
        .expect("set rate");
    engine
        .audio_unified_dispatch(PlayerCommand::SetRepeatMode {
            mode: RepeatMode::One,
        })
        .expect("set repeat");
    engine
        .audio_set_sleep_timer(Some(FfiSleepTimerMode::Minutes { minutes: 30 }))
        .expect("set sleep timer");
    engine
        .audio_unified_dispatch(PlayerCommand::Stop)
        .expect("stop");
    engine
        .mushaf_player_set_rate(1.25)
        .expect("set mushaf rate");

    let reset = engine.audio_reset_playback_settings().expect("reset");
    assert_eq!(reset.sleep_timer, None);
    let main = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("main queue");
    assert_eq!(main.repeat_mode, RepeatMode::Off);
    assert_eq!(engine.mushaf_player_rate().expect("rate"), 1.25);

    play_main(&engine);
    let playing = engine.audio_unified_snapshot().expect("snapshot");
    assert_eq!(playing.playback_state.playback_rate, 1.0);
    assert_eq!(playing.playback_state.repeat_mode, RepeatMode::Off);
}
