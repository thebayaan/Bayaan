//! Starting and repeating verse units, and range ends.

use super::sessions::HAFS;
use super::sessions::entries;
use super::sessions::even_timings;
use super::sessions::session_config;
use super::*;

// @ai-start
/// Warsh verse `ayah` of Al-Fatihah: 1:6 and 1:7 are the two halves of Hafs 1:7.
fn fatihah_unit(ayah: u16) -> AudioUnitTarget {
    AudioUnitTarget::new(CanonicalRewayah::Warsh, 1, ayah, 7, 7)
}

/// Starts a Warsh reciter and mushaf on Al-Fatihah at Hafs 1:7.
fn start_warsh_fatihah(
    start_unit: Option<AudioUnitTarget>,
    range_units: Option<(AudioUnitTarget, AudioUnitTarget)>,
    verse_repeat: u32,
) -> (MushafPlaybackController, Vec<MushafPlayerEffect>) {
    let timings = parse_cdn_timestamps_json(include_str!(
        "../../../tests/fixtures/timings/warsh-14/001.json"
    ))
    .expect("fixture");
    let mut config = session_config(1, None, "Warsh A'n Nafi'");
    config.mushaf_rewayah = RewayahId::Warsh;
    config.start_ayah = 7;
    config.verse_repeat = verse_repeat;
    config.start_unit = start_unit;
    config.range_units = range_units.map(|(first, last)| AudioUnitRange { first, last });
    let mut ctrl = MushafPlaybackController::new();
    ctrl.set_timing_set_class("rw", Some(TimingSetClass::Riwayah));
    let fx = ctrl.start(config, Some(timings));
    (ctrl, fx)
}

fn loaded_at(effects: &[MushafPlayerEffect]) -> Option<(u16, u64)> {
    effects.iter().find_map(|e| match e {
        MushafPlayerEffect::LoadSurahAudio { ayah, seek_ms, .. } => Some((*ayah, *seek_ms)),
        _ => None,
    })
}

#[test]
fn a_start_unit_starts_at_its_own_entry() {
    let (_, fx) = start_warsh_fatihah(Some(fatihah_unit(7)), None, 1);
    assert_eq!(loaded_at(&fx), Some((7, 37_640)));
    // The Hafs verse alone starts where its first half does.
    let (_, fx) = start_warsh_fatihah(None, None, 1);
    assert_eq!(loaded_at(&fx), Some((6, 33_200)));
}

#[test]
fn a_range_set_while_playing_keeps_to_its_units() {
    for is_unit in [true, false] {
        let (mut ctrl, _) = start_warsh_fatihah(None, None, 1);
        ctrl.set_repeat_counts(1, 0);
        if is_unit {
            let (first, last) = (fatihah_unit(6), fatihah_unit(6));
            ctrl.set_unit_range(AudioUnitRange { first, last });
        } else {
            let verse = MushafVerseEndpoint { surah: 1, ayah: 7 };
            ctrl.set_range(Some(verse), Some(verse));
        }
        for _ in 0..10 {
            ctrl.tick(33_300);
        }
        // The first half ends here; the whole Hafs verse goes on with its second half.
        let fx = ctrl.tick(37_600);
        let went_back = matches!(
            fx.first(),
            Some(MushafPlayerEffect::SeekToMs { ayah: 6, .. })
        );
        assert_eq!(went_back, is_unit, "{fx:?}");
    }
}

#[test]
fn repeating_one_unit_loops_only_its_entry() {
    let unit = fatihah_unit(6);
    let (mut ctrl, fx) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 0);
    assert_eq!(loaded_at(&fx), Some((6, 33_200)));
    for _ in 0..10 {
        ctrl.tick(33_300);
    }
    let fx = ctrl.tick(37_600);
    assert!(
        matches!(
            fx.as_slice(),
            [MushafPlayerEffect::SeekToMs {
                position_ms: 33_200,
                ayah: 6,
                ..
            }]
        ),
        "{fx:?}"
    );
}

#[test]
fn a_unit_range_starts_and_ends_at_its_units() {
    let unit = fatihah_unit(7);
    let (mut ctrl, fx) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 1);
    assert_eq!(loaded_at(&fx), Some((7, 37_640)));
    // Previous stays on the range's first unit.
    let fx = ctrl.previous_verse();
    assert!(
        matches!(
            fx.first(),
            Some(MushafPlayerEffect::SeekToMs { ayah: 7, .. })
        ),
        "{fx:?}"
    );

    let unit = fatihah_unit(6);
    let (mut ctrl, _) = start_warsh_fatihah(None, Some((unit.clone(), unit)), 1);
    for _ in 0..10 {
        ctrl.tick(33_300);
    }
    let fx = ctrl.tick(37_600);
    assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
}

#[test]
fn an_untracked_start_at_a_units_verse_one_reports_no_skipped_verse() {
    // Al-Duri 1:1 is Hafs 1:2. Three entries of an unknown rewayah cannot be tracked.
    let unit = AudioUnitTarget::new(CanonicalRewayah::AlDuriAbiAmr, 1, 1, 2, 2);
    for (start_unit, skipped) in [(Some(unit), None), (None, Some("1:2"))] {
        let mut config = session_config(1, None, "unknown");
        config.start_ayah = 2;
        config.start_unit = start_unit;
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(config, Some(sample_timings()));
        let snapshot = ctrl.snapshot();
        assert_eq!(snapshot.numbering_mode, TimingNumberingMode::Disabled);
        assert_eq!(snapshot.ignored_start_verse_key.as_deref(), skipped);
    }
}
// @ai-end

// @ai-start
#[test]
fn the_range_ends_when_playback_steps_past_it_over_entries_of_no_length() {
    // As some recordings have it: everything after 56:27 is timed at 27's end.
    let mut timings = even_timings(27);
    let end = u64::from(27u16) * 5_000;
    timings.extend((28..=96).map(|ayah| MushafAyahTiming {
        ayah,
        start_ms: end,
        end_ms: end,
    }));
    for (range_repeat, seeks_back) in [(1, false), (2, true)] {
        let mut config = session_config(56, Some(((56, 27), (56, 30))), HAFS);
        config.start_ayah = 27;
        config.range_repeat = range_repeat;
        let mut ctrl = MushafPlaybackController::new();
        ctrl.start(config, Some(timings.clone()));
        assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Hafs);
        for _ in 0..3 {
            ctrl.tick(end - 4_900);
        }
        // The tick lands past the end of 27 without having been inside its end margin.
        let fx = ctrl.tick(end + 40);
        if seeks_back {
            assert!(
                matches!(
                    fx.first(),
                    Some(MushafPlayerEffect::SeekToMs { ayah: 27, .. })
                ),
                "{fx:?}"
            );
            assert_eq!(ctrl.range_play_count(), 2);
        } else {
            assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
        }
    }
}

#[test]
fn the_range_ends_on_entering_an_entry_past_it_after_its_last_entry_of_no_length() {
    // Verse 3 has no length and verse 4 starts where it does.
    let timings = entries(&[
        (1, 0, 5_000),
        (2, 5_000, 10_000),
        (3, 10_000, 10_000),
        (4, 10_000, 15_000),
        (5, 15_000, 20_000),
    ]);
    let mut ctrl = MushafPlaybackController::new();
    ctrl.start(
        session_config(113, Some(((113, 1), (113, 3))), HAFS),
        Some(timings),
    );
    ctrl.tick(1_000);
    let fx = ctrl.tick(5_100);
    assert!(
        matches!(
            fx.first(),
            Some(MushafPlayerEffect::EmitAyah { ayah: 2, .. })
        ),
        "{fx:?}"
    );
    let fx = ctrl.tick(10_100);
    assert!(fx.contains(&MushafPlayerEffect::StopPlayer), "{fx:?}");
}

#[test]
fn switching_the_shown_mushaf_renumbers_the_recited_verse() {
    let (mut ctrl, _) = start_warsh_fatihah(None, None, 1);
    assert_eq!(ctrl.current_verse_label().as_deref(), Some("1:6"));
    ctrl.set_mushaf_rewayah(RewayahId::Hafs);
    assert_eq!(ctrl.mushaf_rewayah(), RewayahId::Hafs);
    assert_eq!(ctrl.current_verse_label().as_deref(), Some("1:7"));
}
// @ai-end
