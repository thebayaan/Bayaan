//! Repeat units, unevenly divided verses and user seeks.

use super::*;

// @ai-start
#[test]
fn a_verse_recited_twice_in_a_row_ends_with_its_second_recitation() {
    let raw: Vec<RawAyahTimestamp> = [1, 2, 3, 3, 4]
        .into_iter()
        .zip(0u64..)
        .map(|(ayah_number, i)| RawAyahTimestamp {
            surah_number: 112,
            ayah_number,
            timestamp_from_ms: i * 2_000,
            timestamp_to_ms: (i + 1) * 2_000,
            duration_ms: 2_000,
        })
        .collect();
    let numbering = build_numbering(112, Some(CanonicalRewayah::Hafs), None, &raw);
    assert_eq!(numbering.mode(), TimingNumberingMode::Hafs);
    let mut studio = RepeatStudioController::new();
    studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 112,
            from_ayah: 3,
            to_ayah: 3,
            verse_repeat_count: 2,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering),
        false,
        None,
    );
    let mut tick = |position| studio.tick(AudioSourceKind::Main, position, None, false);
    assert_eq!(tick(5_950), RepeatStudioAction::None);
    assert_eq!(tick(6_500), RepeatStudioAction::None);
    assert_eq!(
        tick(7_950),
        RepeatStudioAction::SeekToMs {
            position_ms: 4_000,
            entry_ayah: 3
        }
    );
    assert_eq!(tick(5_950), RepeatStudioAction::None);
    assert_eq!(tick(7_950), RepeatStudioAction::CompleteAndPause);
}

fn config(
    surah: u16,
    (from_ayah, to_ayah): (u16, u16),
    verse_repeat_count: u32,
) -> RepeatStudioConfig {
    RepeatStudioConfig {
        source: AudioSourceKind::Main,
        surah,
        from_ayah,
        to_ayah,
        verse_repeat_count,
        range_repeat_count: 1,
        mushaf_rewayah: RewayahId::Hafs,
        units: None,
    }
}

/// Entries played, in order, by a Warsh reciter (3 s per entry, from 0 ms) until completion.
fn warsh_entries_played(surah: u16, count: u16, config: RepeatStudioConfig) -> Vec<u16> {
    let raw = make_raw_surah(surah, count, 3_000, 0);
    let numbering = build_numbering(
        surah,
        Some(CanonicalRewayah::Warsh),
        Some(TimingSetClass::Riwayah),
        &raw,
    );
    assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);
    let mut studio = RepeatStudioController::new();
    let mut position = studio
        .start(config, Some(numbering), true, Some(0))
        .expect("start entry");
    let entry_at = |position: u64| u16::try_from(position / 3_000 + 1).expect("entry");
    let mut played = vec![entry_at(position)];
    for now in (0..200_000u64).step_by(100) {
        match studio.tick(AudioSourceKind::Main, position, Some(now), true) {
            RepeatStudioAction::None => {
                position += 100;
                if position.is_multiple_of(3_000) {
                    played.push(entry_at(position));
                }
            }
            RepeatStudioAction::SeekToMs { position_ms, .. } => {
                position = position_ms;
                played.push(entry_at(position));
            }
            RepeatStudioAction::CompleteAndPause => return played,
        }
    }
    panic!("the repeat never completes: {played:?}");
}

#[test]
fn a_unit_never_starts_before_the_selected_range() {
    // Warsh 11:82 holds Hafs 11:83 and the end of Hafs 11:82.
    assert_eq!(
        warsh_entries_played(11, 121, config(11, (83, 83), 2)),
        [82, 82]
    );
    assert_eq!(
        warsh_entries_played(11, 121, config(11, (83, 84), 2)),
        [82, 82, 83, 83]
    );
}

#[test]
fn unevenly_divided_verses_repeat_the_chosen_number_of_times() {
    // Warsh 56:52 holds Hafs 56:49 and the start of 56:50, Warsh 56:53 the rest of 56:50.
    assert_eq!(
        warsh_entries_played(56, 99, config(56, (49, 51), 2)),
        [52, 52, 53, 53, 54, 54]
    );
    // Selected alone, Hafs 56:50 repeats whole.
    assert_eq!(
        warsh_entries_played(56, 99, config(56, (50, 50), 2)),
        [52, 53, 52, 53]
    );
}

#[test]
fn every_entry_is_in_exactly_one_repeat_unit() {
    let vm = RewayahVerseMapService::new();
    for rewayah in [
        CanonicalRewayah::Warsh,
        CanonicalRewayah::AlBazzi,
        CanonicalRewayah::AlDuriAbiAmr,
    ] {
        for surah in 1..=114u16 {
            let count = vm.verse_count(rewayah, surah).expect("verse count");
            let raw = make_raw_surah(surah, count, 3_000, 0);
            let numbering =
                build_numbering(surah, Some(rewayah), Some(TimingSetClass::Riwayah), &raw);
            for entry in 1..=count {
                let unit =
                    |entry| numbering.verse_repeat_span(CanonicalRewayah::Hafs, entry, None, None);
                let (start, end) = unit(entry);
                assert!((start..=end).contains(&entry));
                assert!(
                    (start..=end).all(|member| unit(member) == (start, end)),
                    "{rewayah:?} {surah}:{entry}"
                );
            }
        }
    }
}

const MAIN: AudioSourceKind = AudioSourceKind::Main;

pub(super) fn seek(position_ms: u64, entry_ayah: u16) -> RepeatStudioAction {
    RepeatStudioAction::SeekToMs {
        position_ms,
        entry_ayah,
    }
}

/// Verse `n` of a Hafs surah starts at `n * 3_000 - 2_000` ms.
fn hafs_numbering(surah: u16) -> Arc<TimingNumbering> {
    let raw = make_raw_surah(surah, ayah_count_for_surah(surah), 3_000, 1_000);
    build_numbering(surah, Some(CanonicalRewayah::Hafs), None, &raw)
}

#[test]
fn a_position_from_before_a_user_seek_does_not_undo_it() {
    let started = || {
        let mut studio = RepeatStudioController::new();
        studio.start(
            config(2, (1, 10), 2),
            Some(hafs_numbering(2)),
            false,
            Some(0),
        );
        studio.on_manual_seek(7_500);
        assert_eq!(
            studio.tick(MAIN, 7_500, Some(100), true),
            RepeatStudioAction::None
        );
        studio
    };
    let mut studio = started();
    studio.on_manual_seek(16_500);
    for (position, now) in [(7_600, 200), (16_550, 250), (16_600, 300)] {
        assert_eq!(
            studio.tick(MAIN, position, Some(now), true),
            RepeatStudioAction::None
        );
    }
    assert_eq!(studio.snapshot().current_entry_ayah, 6);

    // A seek into the last moments of a verse lands too, and the verse then repeats.
    let mut studio = started();
    studio.on_manual_seek(18_950);
    assert_eq!(
        studio.tick(MAIN, 18_950, Some(200), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().pending_seek_target_ms, None);
    assert_eq!(studio.tick(MAIN, 18_980, Some(230), true), seek(16_000, 6));

    // A seek that never lands stops being waited for.
    let mut studio = started();
    studio.on_manual_seek(16_500);
    studio.tick(MAIN, 7_600, Some(200), true);
    studio.tick(MAIN, 7_700, Some(2_200), true);
    assert_eq!(studio.snapshot().pending_seek_target_ms, None);
}

#[test]
fn audio_ending_before_the_repeat_seek_is_applied_does_not_use_up_a_pass() {
    let mut studio = RepeatStudioController::new();
    studio.start(
        config(112, (4, 4), 2),
        Some(hafs_numbering(112)),
        true,
        Some(0),
    );
    studio.tick(MAIN, 10_050, Some(50), true);
    assert_eq!(
        studio.tick(MAIN, 12_950, Some(2_950), true),
        seek(10_000, 4)
    );
    assert_eq!(studio.on_track_ended(MAIN, Some(2_960)), seek(10_000, 4));
    assert_eq!(studio.snapshot().verse_play_count, 2);

    // The next end is the second pass's own, even without a tick in between.
    assert_eq!(
        studio.on_track_ended(MAIN, Some(4_000)),
        RepeatStudioAction::CompleteAndPause
    );
}

#[test]
fn a_range_from_verse_1_starts_there_when_timings_arrive_late() {
    let mut studio = RepeatStudioController::new();
    assert_eq!(
        studio.start(config(2, (1, 3), 1), None, true, Some(0)),
        None
    );
    assert_eq!(
        studio.attach_numbering_with_seek(hafs_numbering(2), Some(300)),
        RepeatStudioAction::None
    );
    assert_eq!(studio.tick(MAIN, 58_500, Some(350), true), seek(1_000, 1));
    assert!(studio.is_active());
    assert_eq!(studio.snapshot().range_play_count, 1);
}

#[test]
fn a_seek_reported_slightly_early_twice_keeps_the_pass_count() {
    let mut studio = RepeatStudioController::new();
    studio.start(config(2, (5, 5), 3), Some(hafs_numbering(2)), true, Some(0));
    studio.tick(MAIN, 13_050, Some(50), true);
    assert_eq!(
        studio.tick(MAIN, 15_950, Some(2_950), true),
        seek(13_000, 5)
    );
    for (position, now) in [(12_999, 3_000), (12_999, 3_010), (13_040, 3_050)] {
        assert_eq!(
            studio.tick(MAIN, position, Some(now), true),
            RepeatStudioAction::None
        );
    }
    assert_eq!(studio.snapshot().verse_play_count, 2);
    assert_eq!(studio.snapshot().current_entry_ayah, 5);
}
// @ai-end

// @ai-start
#[test]
fn a_unit_range_repeats_one_half_of_a_divided_verse() {
    for ayah in [6, 7] {
        let unit = AudioUnitTarget::new(CanonicalRewayah::Warsh, 1, ayah, 7, 7);
        let mut selection = config(1, (1, 1), 2);
        selection.mushaf_rewayah = RewayahId::Warsh;
        selection.units = Some(AudioUnitRange {
            first: unit.clone(),
            last: unit,
        });
        assert_eq!(warsh_entries_played(1, 7, selection), [ayah, ayah]);
    }
}
// @ai-end
