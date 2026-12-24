//! Unit tests for the unified audio state.

use super::*;
use crate::coordinator::AdhkarItemSpec;
use crate::mushaf_player::{MushafAyahTiming, MushafVerseEndpoint};
use crate::mushaf_player::{MushafPlaybackConfig, SurahTimings};
use crate::queue::SleepTimer;
use crate::repeat_studio::RepeatStudioConfig;
use crate::timing_numbering::{CanonicalRewayah, TimingNumbering};
use bayaan_models::{AudioTrack, PlaybackStatus, PlayerCommand, RepeatMode, RewayahId};
use std::sync::Arc;

fn make_track(id: &str, source: AudioSourceKind, surah: u16) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source,
        title: format!("Surah {surah}"),
        subtitle: "Hafs".to_owned(),
        artist: "Alafasy".to_owned(),
        url: format!("https://cdn.example/{surah:03}.mp3"),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(120_000),
        surah: Some(surah),
        ayah: None,
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: Some("hafs-1".to_owned()),
    }
}

fn sample_surah_timings(count: u16) -> SurahTimings {
    (1..=count)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 5_000,
            end_ms: u64::from(a) * 5_000,
        })
        .collect()
}

fn sample_mushaf_config(surah: u16, start_ayah: u16) -> MushafPlaybackConfig {
    MushafPlaybackConfig {
        rewayat_id: "hafs-1".to_owned(),
        reciter_id: Some("alafasy".to_owned()),
        reciter_name: "Alafasy".to_owned(),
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
fn atomic_cross_channel_arbitration_main_mushaf_adhkar_word() {
    let mut state = UnifiedAudioState::new();
    assert_eq!(state.active_channel(), AudioChannel::Idle);

    // 1. Start Main surah playback
    let t_main = state.load_queue(
        AudioSourceKind::Main,
        vec![make_track("s1", AudioSourceKind::Main, 1)],
        0,
        true,
    );
    assert_eq!(t_main.active_channel, AudioChannel::Main);
    assert_eq!(t_main.session_mode, AudioSessionMode::Playback);
    assert!(t_main.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::ConfigureAudioSession {
            mode: AudioSessionMode::Playback
        }
    )));

    // 2. Starting Mushaf atomically pauses Main and claims Mushaf channel + lock screen.
    let t_mushaf = state.mushaf_start(sample_mushaf_config(1, 1), Some(sample_surah_timings(7)));
    assert_eq!(t_mushaf.active_channel, AudioChannel::Mushaf);
    assert!(t_mushaf.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::PauseChannel {
            channel: AudioChannel::Main
        }
    )));
    assert!(t_mushaf.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::Pause {
            source: AudioSourceKind::Main
        })
    )));
    assert!(t_mushaf.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio { surah: 1, .. })
    )));
    assert_eq!(
        t_mushaf.lock_screen.as_ref().map(|m| m.source),
        Some(AudioSourceKind::Mushaf)
    );

    // 3. Starting Adhkar atomically pauses Mushaf and claims Adhkar channel.
    let adhkar_item = AdhkarItemSpec::new(make_track("d1", AudioSourceKind::Adhkar, 112), 3);
    let t_adhkar = state
        .start_adhkar_session("morning", "Morning Adhkar", vec![adhkar_item], 0, true)
        .expect("start adhkar");
    assert_eq!(t_adhkar.active_channel, AudioChannel::Adhkar);
    assert!(state.mushaf_player().is_paused());
    assert!(t_adhkar.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::PauseChannel {
            channel: AudioChannel::Mushaf
        }
    )));
    assert!(t_adhkar.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::PausePlayer)
    )));

    // 4. Playing a Word Study clip pauses Adhkar, emits PlayWord, and clears lock screen.
    let t_word = state
        .play_word(
            VerseKey {
                surah: 2,
                ayah: 255,
            },
            3,
            None,
        )
        .expect("play word");
    assert_eq!(t_word.active_channel, AudioChannel::Word);
    assert!(t_word.lock_screen.is_none());
    assert!(t_word.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::PauseChannel {
            channel: AudioChannel::Adhkar
        }
    )));
    assert!(t_word.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::PlayWord { url, .. }
            if url == "https://audio.qurancdn.com/wbw/002_255_003.mp3"
    )));

    // @ai-start
    // Word ending hands the channel back to the paused Adhkar without resuming it.
    let t_end = state.on_word_ended();
    assert_eq!(t_end.active_channel, AudioChannel::Adhkar);
    assert_eq!(t_end.playback_state.status, PlaybackStatus::Paused);
    assert!(matches!(
        t_end.effects.as_slice(),
        [UnifiedAudioEffect::Coordinator(
            AudioEffect::UpdateLockScreen { metadata, .. }
        )] if metadata.source == AudioSourceKind::Adhkar && !metadata.is_playing
    ));
    // @ai-end
}

#[test]
fn mic_active_enforces_strict_mutual_exclusion_and_pauses_ambient() {
    let mut state = UnifiedAudioState::new();

    // Start Mushaf + 2 ambient tracks (Rain + Fireplace) concurrently.
    let _ = state.mushaf_start(sample_mushaf_config(2, 1), Some(sample_surah_timings(5)));
    let t_rain = state.set_ambient(AmbientSoundId::Rain, 0.4, true);
    let t_fire = state.set_ambient(AmbientSoundId::Fireplace, 0.25, true);
    // Ambient must NEVER steal active_channel or emit lock screen updates.
    assert_eq!(t_rain.active_channel, AudioChannel::Mushaf);
    assert_eq!(t_fire.active_channel, AudioChannel::Mushaf);
    assert!(t_fire.ambient_mixer.track(AmbientSoundId::Rain).playing);
    assert!(
        t_fire
            .ambient_mixer
            .track(AmbientSoundId::Fireplace)
            .playing
    );

    // Activating Mic pauses Mushaf AND pauses Ambient AND switches AVAudioSession to MicCapture.
    let t_mic_on = state.set_mic_active(true);
    assert_eq!(t_mic_on.active_channel, AudioChannel::MicActive);
    assert!(t_mic_on.mic_active);
    assert_eq!(t_mic_on.session_mode, AudioSessionMode::MicCapture);
    assert!(t_mic_on.lock_screen.is_none());
    assert!(state.mushaf_player().is_paused());
    assert!(!t_mic_on.ambient_mixer.any_playing());
    assert!(t_mic_on.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::PauseChannel {
            channel: AudioChannel::Mushaf
        }
    )));
    assert!(
        t_mic_on
            .effects
            .iter()
            .any(|e| matches!(e, UnifiedAudioEffect::PauseAllAmbient))
    );
    assert!(t_mic_on.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::ConfigureAudioSession {
            mode: AudioSessionMode::MicCapture
        }
    )));

    // Enabling another ambient track while mic is active MUST NOT start audio into the mic.
    let t_wind_during_mic = state.set_ambient(AmbientSoundId::Wind, 0.5, true);
    assert!(t_wind_during_mic.effects.is_empty());
    assert!(
        !t_wind_during_mic
            .ambient_mixer
            .track(AmbientSoundId::Wind)
            .playing
    );
    assert!(
        t_wind_during_mic
            .ambient_mixer
            .track(AmbientSoundId::Wind)
            .enabled
    );

    // Starting Main playback while MicActive atomically stops recitation & restores Playback session!
    let t_main_preempts_mic = state.load_queue(
        AudioSourceKind::Main,
        vec![make_track("s36", AudioSourceKind::Main, 36)],
        0,
        true,
    );
    assert_eq!(t_main_preempts_mic.active_channel, AudioChannel::Main);
    assert!(!t_main_preempts_mic.mic_active);
    assert_eq!(t_main_preempts_mic.session_mode, AudioSessionMode::Playback);
    assert!(t_main_preempts_mic.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::StopRecitation { reason } if reason == "playback_started"
    )));
    assert!(t_main_preempts_mic.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::ConfigureAudioSession {
            mode: AudioSessionMode::Playback
        }
    )));

    // Re-enter MicActive then cleanly deactivate -> restores Playback session & paused Main.
    let _ = state.set_mic_active(true);
    let t_mic_off = state.set_mic_active(false);
    assert!(!t_mic_off.mic_active);
    // @ai-start
    assert_eq!(t_mic_off.active_channel, AudioChannel::Main);
    assert_eq!(t_mic_off.playback_state.status, PlaybackStatus::Paused);
    // @ai-end
    assert_eq!(t_mic_off.session_mode, AudioSessionMode::Playback);
    assert!(t_mic_off.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::ConfigureAudioSession {
            mode: AudioSessionMode::Playback
        }
    )));
}

#[test]
fn unified_offline_cross_surah_mushaf_playback_never_fetches_cdn() {
    let lookup = |rewayat_id: &str, surah: u16| -> Option<SurahTimings> {
        if rewayat_id != "hafs-1" {
            return None;
        }
        match surah {
            1 => Some(sample_surah_timings(7)),
            2 => Some(sample_surah_timings(5)),
            _ => None,
        }
    };

    let mut state = UnifiedAudioState::new();
    let mut cfg = sample_mushaf_config(1, 7);
    cfg.range_start = Some(MushafVerseEndpoint { surah: 1, ayah: 6 });
    cfg.range_end = Some(MushafVerseEndpoint { surah: 2, ayah: 2 });
    cfg.range_repeat = 2;

    let t_start = state.mushaf_start_with_lookup(cfg, lookup);
    assert_eq!(t_start.active_channel, AudioChannel::Mushaf);
    assert!(!t_start.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
    )));

    // Advance from 1:7 -> 2:1 offline via unified state machine!
    let t_next = state.mushaf_on_surah_ended_with_lookup(lookup);
    assert_eq!(t_next.active_channel, AudioChannel::Mushaf);
    assert_eq!(t_next.mushaf_state.current_surah, 2);
    assert_eq!(t_next.mushaf_state.current_ayah, 1);
    assert!(!t_next.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
    )));
    assert!(t_next.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::LoadSurahAudio {
            surah: 2,
            ayah: 1,
            ..
        })
    )));

    // Step backward from 2:1 -> 1:7 offline via remote SkipPrevious command!
    let t_prev = state.dispatch_command_with_lookup(PlayerCommand::SkipPrevious, lookup);
    assert_eq!(t_prev.mushaf_state.current_surah, 1);
    assert_eq!(t_prev.mushaf_state.current_ayah, 7);
    assert!(!t_prev.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimestamps { .. })
    )));
}

#[test]
fn all_seven_ambient_tracks_round_trip() {
    assert_eq!(AmbientSoundId::ALL.len(), 7);
    for id in AmbientSoundId::ALL {
        assert_eq!(AmbientSoundId::parse(id.as_str()), Some(id));
        assert!(id.asset_filename().ends_with(".mp3"));
    }
}

#[test]
fn main_repeat_studio_eof_loop_sleep_timer_and_auto_clear_invariants() {
    use crate::timing_numbering::{
        RawAyahTimestamp, RewayahVerseMapService, SurahNumberingInput, decide_surah_numbering,
    };

    let raw: Vec<RawAyahTimestamp> = (1..=4u16)
        .map(|a| RawAyahTimestamp {
            surah_number: 112,
            ayah_number: a,
            timestamp_from_ms: u64::from(a - 1) * 3_000,
            timestamp_to_ms: u64::from(a) * 3_000,
            duration_ms: 3_000,
        })
        .collect();
    let vm = RewayahVerseMapService::new();
    let dec = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: Some(CanonicalRewayah::Hafs),
            surah: 112,
            entries: &raw,
            set_class: None,
        },
        &vm,
    );
    let numbering = Arc::new(TimingNumbering::create(
        112,
        dec.mode,
        Some(CanonicalRewayah::Hafs),
        dec.reason,
        &raw,
        &vm,
    ));

    let mut state = UnifiedAudioState::new();
    let _ = state.load_queue(
        AudioSourceKind::Main,
        vec![
            make_track("s112", AudioSourceKind::Main, 112),
            make_track("s113", AudioSourceKind::Main, 113),
        ],
        0,
        true,
    );
    let _ = state.on_track_ready(AudioSourceKind::Main, 12_000);
    let _ = state.set_ambient(AmbientSoundId::Rain, 0.3, true);

    // Start infinite range loop 112:3..=112:4 (ends on surah EOF!)
    let t_start = state
        .start_repeat_studio(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 112,
                from_ayah: 3,
                to_ayah: 4,
                verse_repeat_count: 1,
                range_repeat_count: 0, // infinite
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(Arc::clone(&numbering)),
            true,
            Some(1_000),
        )
        .expect("start repeat studio");
    assert_eq!(t_start.playback_state.repeat_mode, RepeatMode::AyahRange);
    assert!(state.repeat_studio_snapshot().active);

    // Audio reaches EOF on 112:4 -> seeks back to 112:3 (6000ms) and resumes instead of advancing to 113!
    let _ = state.sync_position_ms_at(AudioSourceKind::Main, 6_100, Some(1_100), true);
    let _ = state.sync_position_ms_at(AudioSourceKind::Main, 9_200, Some(4_200), true);
    let t_eof = state.on_track_ended_at(AudioSourceKind::Main, Some(7_000));
    assert_eq!(
        t_eof
            .playback_state
            .current_track
            .as_ref()
            .and_then(|t| t.surah),
        Some(112)
    );
    assert!(t_eof.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs {
            source: AudioSourceKind::Main,
            position_ms: 6_000
        })
    )));
    assert!(t_eof.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::Resume {
            source: AudioSourceKind::Main
        })
    )));

    // SleepTimer::EndOfSurah takes priority over infinite Repeat Studio on EOF and pauses ambient!
    let _ = state
        .set_sleep_timer(Some(SleepTimer::EndOfSurah))
        .expect("end of surah sleep timer");
    let t_sleep_eof = state.on_track_ended_at(AudioSourceKind::Main, Some(13_000));
    assert!(!state.repeat_studio_snapshot().active);
    assert_eq!(t_sleep_eof.playback_state.status, PlaybackStatus::Ended);
    assert_eq!(t_sleep_eof.playback_state.repeat_mode, RepeatMode::Off);
    assert!(!t_sleep_eof.ambient_mixer.any_playing());

    // Switching repeat mode or loading a new queue auto-clears active Repeat Studio cleanly.
    let _ = state
        .start_repeat_studio(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 112,
                from_ayah: 1,
                to_ayah: 2,
                verse_repeat_count: 1,
                range_repeat_count: 0,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            Some(numbering),
            false,
            Some(20_000),
        )
        .expect("restart studio");
    assert!(state.repeat_studio_snapshot().active);
    let _ = state.cycle_repeat_mode();
    assert!(!state.repeat_studio_snapshot().active);
}

#[test]
fn major3_major4_minor2_unified_eof_resume_deferred_seek_and_ambient_pause_with_main() {
    use crate::timing_numbering::{
        RawAyahTimestamp, RewayahVerseMapService, SurahNumberingInput, decide_surah_numbering,
    };

    // 1. MAJOR-3: Unified Mushaf EOF repeat after external pause restores Playing & live Lock Screen!
    let mut state = UnifiedAudioState::new();
    let s1_timings: SurahTimings = (1..=7u16)
        .map(|a| crate::MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 3_000,
            end_ms: u64::from(a) * 3_000,
        })
        .collect();
    let _ = state.mushaf_start(
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/afs".to_owned(),
            surah: 1,
            start_ayah: 7,
            range_start: Some(MushafVerseEndpoint { surah: 1, ayah: 5 }),
            range_end: Some(MushafVerseEndpoint { surah: 1, ayah: 7 }),
            verse_repeat: 1,
            range_repeat: 2,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(s1_timings),
    );
    let t_ext_pause = state.on_external_pause(AudioSourceKind::Mushaf);
    assert!(t_ext_pause.mushaf_state.paused);
    assert_eq!(t_ext_pause.playback_state.status, PlaybackStatus::Paused);

    let t_eof_repeat = state.mushaf_on_surah_ended_with_lookup(|_, _| None);
    assert!(!t_eof_repeat.mushaf_state.paused);
    assert_eq!(t_eof_repeat.playback_state.status, PlaybackStatus::Playing);
    assert_eq!(
        t_eof_repeat.lock_screen.as_ref().map(|l| l.is_playing),
        Some(true),
        "Lock Screen must stay live (`is_playing == true`) after EOF range repeat resume"
    );
    assert!(t_eof_repeat.capabilities.can_pause);

    // 2. MAJOR-4 + MINOR-2: Uncached surah `from_ayah > 1` deferred seek via
    //    `set_repeat_studio_timings_with_seek` AND `CompleteAndPause` honoring `pauseWithMain`
    //    (no unconditional `PauseAllAmbient` on primary pause transition!).
    let _ = state.mushaf_stop();
    let _ = state.load_queue(
        AudioSourceKind::Main,
        vec![make_track("s2", AudioSourceKind::Main, 2)],
        0,
        true,
    );
    let _ = state.on_track_ready(AudioSourceKind::Main, 600_000);
    let _ = state.set_ambient(AmbientSoundId::Rain, 0.35, true);

    let t_start = state
        .start_repeat_studio(
            RepeatStudioConfig {
                source: AudioSourceKind::Main,
                surah: 2,
                from_ayah: 3,
                to_ayah: 4,
                verse_repeat_count: 1,
                range_repeat_count: 1,
                mushaf_rewayah: RewayahId::Hafs,
                units: None,
            },
            None, // uncached!
            true,
            Some(1_000),
        )
        .expect("start uncached studio");
    assert!(state.repeat_studio_snapshot().pending_initial_seek);
    assert!(!t_start.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs { .. })
    )));

    let raw_s2: Vec<RawAyahTimestamp> = (1..=6u16)
        .map(|a| RawAyahTimestamp {
            surah_number: 2,
            ayah_number: a,
            timestamp_from_ms: u64::from(a - 1) * 3_000 + 1_000,
            timestamp_to_ms: u64::from(a) * 3_000 + 1_000,
            duration_ms: 3_000,
        })
        .collect();
    let vm = RewayahVerseMapService::new();
    let dec = decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: Some(CanonicalRewayah::Hafs),
            surah: 2,
            entries: &raw_s2,
            set_class: None,
        },
        &vm,
    );
    let numbering_s2 = Arc::new(TimingNumbering::create(
        2,
        dec.mode,
        Some(CanonicalRewayah::Hafs),
        dec.reason,
        &raw_s2,
        &vm,
    ));
    // Ayah 3 starts at 7,000 ms
    let t_attach = state.set_repeat_studio_timings_with_seek(numbering_s2, Some(1_300));
    assert!(!state.repeat_studio_snapshot().pending_initial_seek);
    assert!(t_attach.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::SeekToMs {
            source: AudioSourceKind::Main,
            position_ms: 7_000,
        })
    )));

    // Land at 7,050 ms, advance to ayah 4 end (12,920 ms) -> `CompleteAndPause` pauses Main
    // WITHOUT emitting unconditional `PauseAllAmbient` so `ambientMixer.pauseWithMain` is honored!
    let _ = state.sync_position_ms_at(AudioSourceKind::Main, 7_050, Some(1_400), true);
    let _ = state.sync_position_ms_at(AudioSourceKind::Main, 10_200, Some(4_500), true);
    let t_complete = state.sync_position_ms_at(AudioSourceKind::Main, 12_920, Some(7_200), true);
    assert_eq!(t_complete.playback_state.status, PlaybackStatus::Paused);
    assert_eq!(t_complete.playback_state.repeat_mode, RepeatMode::Off);
    assert!(t_complete.effects.iter().any(|e| matches!(
        e,
        UnifiedAudioEffect::Coordinator(AudioEffect::Pause {
            source: AudioSourceKind::Main
        })
    )));
    assert!(
        !t_complete
            .effects
            .iter()
            .any(|e| matches!(e, UnifiedAudioEffect::PauseAllAmbient)),
        "RepeatStudio CompleteAndPause must not unconditionally emit PauseAllAmbient (MINOR-2)"
    );
}
