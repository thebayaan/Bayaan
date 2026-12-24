//! Loading, pausing while loading, untracked surahs, intros and repeated entries.

use super::*;

// @ai-start
pub(super) fn even_timings(ayahs: u16) -> Vec<MushafAyahTiming> {
    (1..=ayahs)
        .map(|ayah| MushafAyahTiming {
            ayah,
            start_ms: u64::from(ayah - 1) * 5_000,
            end_ms: u64::from(ayah) * 5_000,
        })
        .collect()
}

pub(super) fn session_config(
    surah: u16,
    range: Option<((u16, u16), (u16, u16))>,
    rewayah: &str,
) -> MushafPlaybackConfig {
    let endpoint = |(surah, ayah)| MushafVerseEndpoint { surah, ayah };
    MushafPlaybackConfig {
        rewayat_id: "rw".to_owned(),
        reciter_id: None,
        reciter_name: "Reciter".to_owned(),
        server_url: "https://s.example/x/".to_owned(),
        surah,
        start_ayah: 1,
        range_start: range.map(|(a, _)| endpoint(a)),
        range_end: range.map(|(_, b)| endpoint(b)),
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some(rewayah.to_owned()),
        mushaf_rewayah: RewayahId::Hafs,
        start_unit: None,
        range_units: None,
    }
}

pub(super) const HAFS: &str = "Hafs A'n Assem";
const SHUBAH: &str = "Shu'bah A'n Assem";

fn loaded_auto_play(effects: &[MushafPlayerEffect]) -> Option<bool> {
    effects.iter().find_map(|e| match e {
        MushafPlayerEffect::LoadSurahAudio { auto_play, .. } => Some(*auto_play),
        _ => None,
    })
}

/// Plays surah 113 and steps past its last verse, so surah 114 waits for a fetch.
fn stepping_into_unfetched_114(
    paused: bool,
) -> (MushafPlaybackController, Vec<MushafPlayerEffect>) {
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start(
        session_config(113, Some(((113, 1), (114, 6))), HAFS),
        Some(even_timings(5)),
    );
    if paused {
        ctrl.pause();
    }
    let mut fx = Vec::new();
    for _ in 0..5 {
        fx = ctrl.next_verse();
    }
    assert_eq!(ctrl.current_surah(), 114);
    assert!(ctrl.is_loading());
    (ctrl, fx)
}

#[test]
fn pause_while_timings_load_is_kept_when_they_arrive() {
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start(session_config(114, None, HAFS), None);
    ctrl.pause();
    let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
    assert_eq!(loaded_auto_play(&fx), Some(false));
    assert!(ctrl.is_paused());
}

#[test]
fn pause_while_timing_vote_is_pending_is_kept_when_it_completes() {
    // Seven entries fit both the Warsh and the Hafs count of Al-Fatihah.
    let mut ctrl = MushafPlaybackController::new();
    let fx = ctrl.start(
        session_config(1, None, "Warsh A'n Nafi'"),
        Some(even_timings(7)),
    );
    assert!(
        fx.iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimingVoteSamples { .. })),
        "{fx:?}"
    );
    assert!(ctrl.is_loading());
    ctrl.pause();
    let fx = ctrl.complete_timing_vote("rw", TimingSetClass::Hafs);
    assert_eq!(loaded_auto_play(&fx), Some(false));
    assert!(ctrl.is_paused());
}

#[test]
fn resume_while_timings_load_plays_the_new_surah_only() {
    let (mut ctrl, _) = stepping_into_unfetched_114(true);
    let fx = ctrl.resume();
    assert!(
        matches!(
            fx.as_slice(),
            [
                MushafPlayerEffect::EmitState { playback_state, surah: 114, ayah: 1 },
                MushafPlayerEffect::FetchTimestamps { surah: 114, .. },
            ] if playback_state == "loading"
        ),
        "{fx:?}"
    );
    assert!(ctrl.set_rate(1.5).is_empty());
    let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
    assert_eq!(loaded_auto_play(&fx), Some(true));
    assert!(!ctrl.is_paused());
    assert!(
        fx.iter()
            .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { rate, .. } if *rate == 1.5))
    );
}

#[test]
fn resume_during_a_timing_vote_reloads_and_keeps_the_last_verse_target() {
    // Previous from 2:1 targets the last entry of Al-Fatihah, whose seven entries need a vote.
    let mut ctrl = MushafPlaybackController::new();
    let mut config = session_config(2, None, "Warsh A'n Nafi'");
    config.mushaf_rewayah = RewayahId::Warsh;
    ctrl.start(config, None);
    ctrl.provide_timestamps("rw", 2, even_timings(285));
    ctrl.previous_verse();
    ctrl.provide_timestamps("rw", 1, even_timings(7));
    assert_eq!(ctrl.current_surah(), 1);
    assert!(ctrl.is_loading());
    ctrl.pause();
    let fx = ctrl.resume();
    assert!(
        fx.iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { surah: 1, .. }))
    );
    assert!(
        ctrl.complete_timing_vote("rw", TimingSetClass::Riwayah)
            .is_empty()
    );
    let fx = ctrl.provide_timestamps("rw", 1, even_timings(7));
    assert_eq!(loaded_auto_play(&fx), Some(true));
    assert_eq!(ctrl.current_ayah(), 7);
}

#[test]
fn external_pause_of_the_previous_surah_does_not_pause_the_loading_one() {
    let (mut ctrl, _) = stepping_into_unfetched_114(false);
    assert!(ctrl.on_external_pause().is_empty());
    let fx = ctrl.provide_timestamps("rw", 114, even_timings(6));
    assert_eq!(loaded_auto_play(&fx), Some(true));
}

#[test]
fn waiting_for_timings_pauses_the_previous_surah_and_ignores_its_end() {
    let (mut ctrl, fx) = stepping_into_unfetched_114(false);
    assert!(matches!(
        fx.as_slice(),
        [
            MushafPlayerEffect::EmitState { .. },
            MushafPlayerEffect::PausePlayer,
            MushafPlayerEffect::FetchTimestamps { surah: 114, .. },
        ]
    ));
    assert!(!ctrl.is_paused());
    assert!(ctrl.on_surah_ended().is_empty());
    assert!(ctrl.is_active());
    assert_eq!(ctrl.current_surah(), 114);

    // A paused player needs no second pause.
    let (_, fx) = stepping_into_unfetched_114(true);
    assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
}

#[test]
fn starting_an_unfetched_surah_pauses_the_running_one() {
    let mut ctrl = MushafPlaybackController::new();
    let fx = ctrl.start(session_config(113, None, HAFS), Some(even_timings(5)));
    assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
    let fx = ctrl.start(session_config(114, None, HAFS), None);
    assert!(fx.contains(&MushafPlayerEffect::PausePlayer));
    assert!(!ctrl.is_paused());
    // Nothing of this session sounds yet, so a further start has nothing to pause.
    let fx = ctrl.start(session_config(112, None, HAFS), None);
    assert!(!fx.contains(&MushafPlayerEffect::PausePlayer));
}

#[test]
fn audio_loaded_without_timings_still_resumes_and_advances() {
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start(session_config(113, None, HAFS), None);
    let fx = ctrl.provide_timestamps("rw", 113, Vec::new());
    assert_eq!(loaded_auto_play(&fx), Some(true));
    ctrl.pause();
    assert!(ctrl.resume().contains(&MushafPlayerEffect::ResumePlayer));
    ctrl.on_surah_ended();
    assert_eq!(ctrl.current_surah(), 114);
}

#[test]
fn replaced_recordings_load_with_their_version_query() {
    let url_for = |surah: u16| {
        let mut ctrl = MushafPlaybackController::new();
        let mut config = session_config(surah, None, HAFS);
        config.rewayat_id = "4b4c0de9-da86-4ba1-a674-c51e17db05ff".to_owned();
        ctrl.start(config, Some(even_timings(ayah_count_for_surah(surah))))
            .into_iter()
            .find_map(|e| match e {
                MushafPlayerEffect::LoadSurahAudio { url, .. } => Some(url),
                _ => None,
            })
    };
    assert_eq!(
        url_for(113).as_deref(),
        Some("https://s.example/x/113.mp3?v=2")
    );
    assert_eq!(url_for(1).as_deref(), Some("https://s.example/x/001.mp3"));
}

pub(super) fn entries(list: &[(u16, u64, u64)]) -> Vec<MushafAyahTiming> {
    list.iter()
        .map(|&(ayah, start_ms, end_ms)| MushafAyahTiming {
            ayah,
            start_ms,
            end_ms,
        })
        .collect()
}

fn loaded(effects: &[MushafPlayerEffect]) -> Option<(u16, u16, u64)> {
    effects.iter().find_map(|e| match e {
        MushafPlayerEffect::LoadSurahAudio {
            surah,
            ayah,
            seek_ms,
            ..
        } => Some((*surah, *ayah, *seek_ms)),
        _ => None,
    })
}

#[test]
fn a_repeated_range_recites_a_later_surah_without_verse_tracking() {
    // Surah 112 lacks verse 3, so its verses cannot be told apart.
    let lookup = |_: &str, surah: u16| match surah {
        111 | 113 => Some(even_timings(5)),
        _ => Some(entries(&[
            (1, 0, 2_000),
            (2, 2_000, 4_000),
            (4, 4_000, 6_000),
        ])),
    };
    let mut config = session_config(111, Some(((111, 5), (113, 2))), SHUBAH);
    config.start_ayah = 5;
    config.verse_repeat = 2;
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start_with_lookup(config, lookup);
    ctrl.on_surah_ended_with_lookup(lookup);
    assert_eq!(ctrl.verse_play_count(), 2);

    let fx = ctrl.on_surah_ended_with_lookup(lookup);
    assert_eq!(loaded(&fx), Some((112, 0, 0)), "{fx:?}");
    assert_eq!(loaded_auto_play(&fx), Some(true));
    assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Disabled);

    // Recited once, then the range goes on with verse repeats.
    let fx = ctrl.on_surah_ended_with_lookup(lookup);
    assert_eq!(loaded(&fx), Some((113, 1, 0)), "{fx:?}");
    assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Hafs);
    assert_eq!(ctrl.verse_repeat_count(), 2);
}

#[test]
fn starting_a_repeat_without_verse_tracking_is_refused_even_after_a_timing_vote() {
    let refused = |fx: &[MushafPlayerEffect]| {
        fx.iter().any(|e| {
            matches!(e, MushafPlayerEffect::EmitError { message }
                if message == VERSE_TIMING_UNAVAILABLE_ERROR)
        })
    };
    let mut config = session_config(112, None, SHUBAH);
    config.verse_repeat = 2;
    let mut ctrl = MushafPlaybackController::new();
    assert!(refused(&ctrl.start(config, Some(even_timings(3)))));
    assert!(!ctrl.is_active());

    let mut config = session_config(1, None, "Warsh A'n Nafi'");
    config.verse_repeat = 2;
    ctrl.start(config, Some(even_timings(7)));
    assert!(ctrl.is_loading());
    assert!(refused(
        &ctrl.complete_timing_vote("rw", TimingSetClass::Unknown)
    ));
    assert!(!ctrl.is_active());
}

#[test]
fn playback_from_verse_1_starts_at_the_verse_without_a_basmala_flash() {
    let mut ctrl = MushafPlaybackController::new();
    let fx = ctrl.start(session_config(2, None, HAFS), Some(sample_timings()));
    assert_eq!(loaded(&fx), Some((2, 1, 4_000)));
    assert_eq!(ctrl.position_ms(), 4_000);
    // The old position is still reported until the seek lands.
    assert!(ctrl.tick(0).is_empty());
    assert!(!ctrl.snapshot().in_basmala_intro);
}

#[test]
fn next_in_the_basmala_intro_goes_to_verse_1_and_previous_does_nothing() {
    let mut ctrl = MushafPlaybackController::new();
    let mut config = session_config(2, Some(((2, 1), (2, 3))), HAFS);
    config.start_ayah = 3;
    ctrl.start(config, Some(sample_timings()));
    ctrl.tick(15_000);
    ctrl.tick(15_100);
    // Scrubbed back before verse 1.
    assert_eq!(
        ctrl.tick(500),
        vec![MushafPlayerEffect::EmitBasmalaIntro { surah: 2 }]
    );
    assert!(ctrl.previous_verse().is_empty());
    let fx = ctrl.next_verse();
    assert!(
        matches!(
            fx.as_slice(),
            [
                MushafPlayerEffect::SeekToMs {
                    position_ms: 4_000,
                    surah: 2,
                    ayah: 1
                },
                MushafPlayerEffect::EmitAyah { ayah: 1, .. },
                MushafPlayerEffect::EmitBasmalaIntro { surah: 0 },
            ]
        ),
        "{fx:?}"
    );
    assert!(!ctrl.snapshot().in_basmala_intro);
}

#[test]
fn a_verse_recited_twice_in_a_row_ends_with_its_second_recitation() {
    let timings = entries(&[
        (1, 0, 2_000),
        (2, 2_000, 6_000),
        (3, 6_000, 8_000),
        (3, 8_000, 10_000),
        (4, 10_000, 12_000),
    ]);
    let mut config = session_config(112, Some(((112, 3), (112, 3))), HAFS);
    config.start_ayah = 3;
    config.verse_repeat = 2;
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start(config, Some(timings));
    for pass in 1..=2 {
        for position in [6_050, 6_200, 7_980, 8_500] {
            assert!(ctrl.tick(position).is_empty(), "pass {pass}, {position} ms");
        }
        let fx = ctrl.tick(9_980);
        if pass == 1 {
            assert!(matches!(
                fx.first(),
                Some(MushafPlayerEffect::SeekToMs {
                    position_ms: 6_000,
                    ayah: 3,
                    ..
                })
            ));
        } else {
            assert!(fx.contains(&MushafPlayerEffect::StopPlayer));
        }
    }
}

/// Entries played, in order, by a Warsh reciter (3 s per entry, from 0 ms) until the stop.
fn warsh_entries_played(range: ((u16, u16), (u16, u16)), entries: u16) -> Vec<u16> {
    let ((surah, start_ayah), _) = range;
    let mut config = session_config(surah, Some(range), "Warsh A'n Nafi'");
    config.start_ayah = start_ayah;
    config.verse_repeat = 2;
    let timings = (1..=entries)
        .map(|ayah| MushafAyahTiming {
            ayah,
            start_ms: u64::from(ayah - 1) * 3_000,
            end_ms: u64::from(ayah) * 3_000,
        })
        .collect();
    let mut ctrl = MushafPlaybackController::new();
    ctrl.set_timing_set_class("rw", Some(TimingSetClass::Riwayah));
    let fx = ctrl.start(config, Some(timings));
    let (_, first, mut position) = loaded(&fx).expect("loaded");
    assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Riwayah);
    let mut played = vec![first];
    for _ in 0..2_000 {
        position += 100;
        for effect in ctrl.tick(position) {
            match effect {
                MushafPlayerEffect::SeekToMs {
                    position_ms, ayah, ..
                } => {
                    position = position_ms;
                    played.push(ayah);
                }
                MushafPlayerEffect::EmitAyah { ayah, .. } if played.last() != Some(&ayah) => {
                    played.push(ayah);
                }
                MushafPlayerEffect::StopPlayer => return played,
                _ => {}
            }
        }
    }
    panic!("the repeat never ends: {played:?}");
}

#[test]
fn verses_a_rewayah_divides_unevenly_repeat_within_the_range_and_move_on() {
    assert_eq!(
        warsh_entries_played(((11, 83), (11, 84)), 121),
        [82, 82, 83, 83]
    );
    assert_eq!(
        warsh_entries_played(((56, 49), (56, 51)), 99),
        [52, 52, 53, 53, 54, 54]
    );
    assert_eq!(
        warsh_entries_played(((56, 50), (56, 50)), 99),
        [52, 53, 52, 53]
    );
}
// @ai-end
