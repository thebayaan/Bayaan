//! Split and merged verses, short ayahs, seek settling and late timings.

use super::*;

#[test]
fn bazzi_split_verse_112_3_plays_both_entries_before_looping_and_honors_2000ms_settle() {
    // Bazzi Surah 112 has 5 entries where Hafs 112:3 spans entries 3..=4!
    let raw = make_raw_surah(112, 5, 3_000, 1_000);
    let numbering = build_numbering(112, Some(CanonicalRewayah::AlBazzi), None, &raw);
    assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);

    let mut studio = RepeatStudioController::new();
    let start_ms = studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 112,
            from_ayah: 3,
            to_ayah: 3,
            verse_repeat_count: 2,
            range_repeat_count: 2,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering),
        true,
        Some(10_000),
    );
    // Entry 3 starts at 7,000 ms
    assert_eq!(start_ms, Some(7_000));

    // Seek lands at 7,050 ms -> settle clears immediately.
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 7_050, Some(10_100), true),
        RepeatStudioAction::None
    );

    // End of entry 3 (9,920 ms): MUST NOT loop yet (Hafs 112:3 spans entries 3..=4)!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 9_920, Some(12_900), true),
        RepeatStudioAction::None
    );

    // Enter entry 4 (10,200 ms): verse_play_count MUST stay 1!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 10_200, Some(13_200), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().verse_play_count, 1);

    // End of entry 4 (12,920 ms): NOW loops back to entry 3 (7,000 ms), play_count 1 -> 2!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 12_920, Some(15_900), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 7_000,
            entry_ayah: 3
        }
    );
    assert_eq!(studio.snapshot().verse_play_count, 2);

    // Slow HTTP AVPlayer seek latency: 15 stale pre-seek ticks over 1,500 ms (< 2,000 ms)
    // MUST ALL be ignored without burning pass 2 or range_play_count!
    for i in 1..=15u64 {
        assert_eq!(
            studio.tick(
                AudioSourceKind::Main,
                12_950 + i * 20,
                Some(15_900 + i * 100),
                true
            ),
            RepeatStudioAction::None,
            "stale pre-seek frame {i} within 2000ms settle window must not fire repeat"
        );
    }
    assert_eq!(studio.snapshot().verse_play_count, 2);
    assert_eq!(studio.snapshot().range_play_count, 1);

    // Seek finally lands at 7,100 ms (1,600 ms after seek issued) -> clears settle cleanly.
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 7_100, Some(17_500), true),
        RepeatStudioAction::None
    );
    // Advance through entry 3 -> entry 4 on pass 2 (verse_play_count remains 2).
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 10_500, Some(20_500), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().verse_play_count, 2);

    // End of entry 4 pass 2 -> triggers range repeat pass 1 -> 2, looping back to entry 3!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 12_920, Some(22_900), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 7_000,
            entry_ayah: 3
        }
    );
    assert_eq!(studio.snapshot().range_play_count, 2);
    assert_eq!(studio.snapshot().verse_play_count, 1);

    // Range pass 2: verse pass 1 -> 2 -> final completion!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 7_050, Some(23_100), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 10_500, Some(26_000), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 12_920, Some(28_500), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 7_000,
            entry_ayah: 3
        }
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 7_050, Some(28_700), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 10_500, Some(31_500), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 12_920, Some(34_000), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio.is_active());
}

#[test]
fn warsh_2_255_split_and_2_1_2_merged_and_infinite_vs_finite_semantics() {
    // Warsh Surah 2 has 285 entries: Hafs 2:1-2 merged in entry 1, Hafs 2:255 split across 253..=254!
    let raw = make_raw_surah(2, 285, 2_000, 500);
    let numbering = build_numbering(2, Some(CanonicalRewayah::Warsh), None, &raw);
    assert_eq!(numbering.mode(), TimingNumberingMode::Riwayah);

    // 1. Infinite single-verse loop on split Ayat al-Kursi (Hafs 2:255 -> entries 253..=254)
    let mut studio = RepeatStudioController::new();
    let start_ms = studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 255,
            to_ayah: 255,
            verse_repeat_count: 0, // infinite
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(Arc::clone(&numbering)),
        true,
        Some(1_000),
    );
    let e253_start = numbering
        .entry_by_ayah(253)
        .expect("e253")
        .timestamp_from_ms;
    let e253_end = numbering.entry_by_ayah(253).expect("e253").timestamp_to_ms;
    let e254_end = numbering.entry_by_ayah(254).expect("e254").timestamp_to_ms;
    assert_eq!(start_ms, Some(e253_start));

    // Land on 253, reach end of 253 -> MUST advance to 254 (no early loop!)
    assert_eq!(
        studio.tick(AudioSourceKind::Main, e253_start + 100, Some(1_100), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, e253_end - 80, Some(2_900), true),
        RepeatStudioAction::None
    );
    // Enter 254, reach end of 254 -> infinite loop back to 253!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, e253_end + 100, Some(3_100), true),
        RepeatStudioAction::None
    );
    for pass in 0..3u64 {
        let t = 5_000 + pass * 4_000;
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e254_end - 80, Some(t), true),
            RepeatStudioAction::SeekToMs {
                position_ms: e253_start,
                entry_ayah: 253
            }
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e253_start + 50, Some(t + 100), true),
            RepeatStudioAction::None
        );
        assert_eq!(
            studio.tick(AudioSourceKind::Main, e253_end + 100, Some(t + 2_100), true),
            RepeatStudioAction::None
        );
    }
    assert!(studio.is_active());

    // 2. Merged Hafs 2:1..=2:2 (both map to entry 1) with range_repeat_count = 1 -> stops after 1 pass!
    let e1_start = numbering.entry_by_ayah(1).expect("e1").timestamp_from_ms;
    let e1_end = numbering.entry_by_ayah(1).expect("e1").timestamp_to_ms;
    let _ = studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 1,
            to_ayah: 2,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering),
        false,
        Some(20_000),
    );
    // Basmala intro (before e1_start = 500ms) -> ignored
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 200, Some(20_200), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, e1_start + 100, Some(20_600), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, e1_end - 80, Some(22_400), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio.is_active());
}

#[test]
fn major2_short_ayahs_20_1_541ms_450ms_and_105ms_execute_all_3_repeats_without_double_trigger() {
    // 1. Real production `20:1` ("طه"): 140..681 ms (541 ms) with 3x verse repeat!
    let surah_20_raw = vec![
        RawAyahTimestamp {
            surah_number: 20,
            ayah_number: 1,
            timestamp_from_ms: 140,
            timestamp_to_ms: 681,
            duration_ms: 541,
        },
        RawAyahTimestamp {
            surah_number: 20,
            ayah_number: 2,
            timestamp_from_ms: 681,
            timestamp_to_ms: 4_200,
            duration_ms: 3_519,
        },
    ];
    let numbering_20 = build_numbering(20, Some(CanonicalRewayah::Hafs), None, &surah_20_raw);
    let mut studio = RepeatStudioController::new();
    let initial = studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 20,
            from_ayah: 1,
            to_ayah: 1,
            verse_repeat_count: 3,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering_20),
        true,
        Some(1_000),
    );
    assert_eq!(initial, Some(140));
    // Pre-seek Basmala 0 ms must NOT clear pending seek to 140 ms!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 0, Some(1_050), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().pending_seek_target_ms, Some(140));
    // Land at 150 ms -> clears settle and returns None.
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 150, Some(1_100), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().pending_seek_target_ms, None);

    // Pass 1 end (561 ms): triggers pass 1 -> 2 (`SeekToMs { 140 }`).
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 561, Some(1_510), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 140,
            entry_ayah: 1,
        }
    );
    assert_eq!(studio.snapshot().verse_play_count, 2);

    // Stale pre-seek ticks while AVPlayer.seek(0.14) is in flight (590, 620, 650, 680, 720 ms):
    // Previously `590.abs_diff(140) = 450 <= 500` falsely cleared settle and fell through!
    for (i, stale_pos) in [561u64, 590, 620, 650, 680, 720].into_iter().enumerate() {
        assert_eq!(
            studio.tick(
                AudioSourceKind::Main,
                stale_pos,
                Some(1_560 + (i as u64) * 50),
                true
            ),
            RepeatStudioAction::None,
            "stale pre-seek position {stale_pos}ms on 20:1 must NOT double-trigger repeat"
        );
        assert_eq!(studio.snapshot().verse_play_count, 2);
        assert!(studio.is_active());
    }

    // Seek lands on pass 2 (145 ms) -> clears settle and returns None.
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 145, Some(1_900), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().pending_seek_target_ms, None);
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 320, Some(2_075), true),
        RepeatStudioAction::None
    );

    // Pass 2 end (565 ms) -> triggers pass 2 -> 3 (`SeekToMs { 140 }`).
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 565, Some(2_320), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 140,
            entry_ayah: 1,
        }
    );
    assert_eq!(studio.snapshot().verse_play_count, 3);
    // Stale pre-seek ticks on pass 2 -> 3 must also be ignored cleanly!
    for (i, stale_pos) in [590u64, 620, 660].into_iter().enumerate() {
        assert_eq!(
            studio.tick(
                AudioSourceKind::Main,
                stale_pos,
                Some(2_370 + (i as u64) * 50),
                true
            ),
            RepeatStudioAction::None
        );
        assert_eq!(studio.snapshot().verse_play_count, 3);
        assert!(studio.is_active());
    }

    // Seek lands on pass 3 (150 ms), plays to end (565 ms) -> NOW completes and pauses!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 150, Some(2_550), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 565, Some(2_965), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio.is_active());

    // 2. Explicit 450 ms ayah (`140..590`) with 3x repeat and stale pre-seek ticks!
    let short_450_raw = vec![
        RawAyahTimestamp {
            surah_number: 20,
            ayah_number: 1,
            timestamp_from_ms: 140,
            timestamp_to_ms: 590,
            duration_ms: 450,
        },
        RawAyahTimestamp {
            surah_number: 20,
            ayah_number: 2,
            timestamp_from_ms: 590,
            timestamp_to_ms: 3_000,
            duration_ms: 2_410,
        },
    ];
    let numbering_450 = build_numbering(20, Some(CanonicalRewayah::Hafs), None, &short_450_raw);
    let mut studio450 = RepeatStudioController::new();
    let _ = studio450.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 20,
            from_ayah: 1,
            to_ayah: 1,
            verse_repeat_count: 3,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering_450),
        false,
        Some(10_000),
    );
    // Pass 1 -> 2 at 480 ms (margin = min(120, 450/4) = 112 ms -> end_trigger = 478 ms)
    assert_eq!(
        studio450.tick(AudioSourceKind::Main, 480, Some(10_340), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 140,
            entry_ayah: 1,
        }
    );
    assert_eq!(studio450.snapshot().verse_play_count, 2);
    // Stale ticks at 490, 520, 560, 585 ms MUST ALL return None without double-triggering!
    for (i, stale) in [490u64, 520, 560, 585].into_iter().enumerate() {
        assert_eq!(
            studio450.tick(
                AudioSourceKind::Main,
                stale,
                Some(10_390 + (i as u64) * 50),
                true
            ),
            RepeatStudioAction::None
        );
        assert_eq!(studio450.snapshot().verse_play_count, 2);
    }
    // Land -> pass 2 -> 3 -> land -> pass 3 completes!
    assert_eq!(
        studio450.tick(AudioSourceKind::Main, 160, Some(10_650), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio450.tick(AudioSourceKind::Main, 480, Some(10_970), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 140,
            entry_ayah: 1,
        }
    );
    assert_eq!(studio450.snapshot().verse_play_count, 3);
    assert_eq!(
        studio450.tick(AudioSourceKind::Main, 160, Some(11_050), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio450.tick(AudioSourceKind::Main, 480, Some(11_370), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio450.is_active());

    // 3. Ultra-short 105 ms ayah (`113:4`, `23595..23700`) executes all 3 passes cleanly!
    let ultra_short_raw = vec![
        RawAyahTimestamp {
            surah_number: 113,
            ayah_number: 4,
            timestamp_from_ms: 23_595,
            timestamp_to_ms: 23_700,
            duration_ms: 105,
        },
        RawAyahTimestamp {
            surah_number: 113,
            ayah_number: 5,
            timestamp_from_ms: 23_700,
            timestamp_to_ms: 27_000,
            duration_ms: 3_300,
        },
    ];
    let numbering_113 = build_numbering(113, Some(CanonicalRewayah::Hafs), None, &ultra_short_raw);
    let mut studio113 = RepeatStudioController::new();
    let _ = studio113.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 113,
            from_ayah: 4,
            to_ayah: 4,
            verse_repeat_count: 3,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering_113),
        true,
        Some(20_000),
    );
    // Land at 23,600 (clears settle without triggering at opening ms!)
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_600, Some(20_050), true),
        RepeatStudioAction::None
    );
    // Opening ms 23,620 must NOT trigger (margin scaled to 105/4 = 26 ms -> trigger >= 23,674)
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_620, Some(20_070), true),
        RepeatStudioAction::None
    );
    // End of pass 1 (23,680) -> pass 2; stale 23,695 ignored -> land 23,605 -> pass 3 -> complete!
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_680, Some(20_130), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 23_595,
            entry_ayah: 4,
        }
    );
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_695, Some(20_180), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio113.snapshot().verse_play_count, 2);
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_605, Some(20_230), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_680, Some(20_305), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 23_595,
            entry_ayah: 4,
        }
    );
    assert_eq!(studio113.snapshot().verse_play_count, 3);
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_605, Some(20_360), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio113.tick(AudioSourceKind::Main, 23_680, Some(20_435), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio113.is_active());
}

#[test]
fn major2_seek_settle_timeout_tick_never_falls_through_and_burns_repeat_count() {
    let raw = make_raw_surah(1, 7, 3_000, 0);
    let numbering = build_numbering(1, Some(CanonicalRewayah::Hafs), None, &raw);
    let mut studio = RepeatStudioController::new();
    let _ = studio.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 1,
            from_ayah: 2,
            to_ayah: 2,
            verse_repeat_count: 2,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        Some(numbering),
        false,
        Some(1_000),
    );
    // Trigger pass 1 -> 2 at 5,920 ms (ayah 2 = 3,000..6,000)
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 5_920, Some(4_000), true),
        RepeatStudioAction::SeekToMs {
            position_ms: 3_000,
            entry_ayah: 2,
        }
    );
    assert_eq!(studio.snapshot().verse_play_count, 2);

    // Stale pre-seek tick at exact 2,000 ms timeout (`6,000 - 4,000 = 2,000 ms`) with stale
    // position 5,950 ms MUST clear `pending_seek_target_ms` AND return `None` without burning
    // pass 2 or completing!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 5_950, Some(6_000), true),
        RepeatStudioAction::None
    );
    assert_eq!(studio.snapshot().pending_seek_target_ms, None);
    assert_eq!(studio.snapshot().verse_play_count, 2);
    assert!(studio.is_active());

    // Next tick lands at 3,050 ms -> plays pass 2 normally and completes at 5,920 ms!
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 3_050, Some(6_050), true),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio.tick(AudioSourceKind::Main, 5_920, Some(8_920), true),
        RepeatStudioAction::CompleteAndPause
    );
    assert!(!studio.is_active());
}

#[test]
fn major4_pending_initial_seek_on_uncached_surah_with_from_ayah_gt_1_seeks_on_timing_arrival() {
    let raw_s2 = make_raw_surah(2, 286, 2_000, 1_000);
    let numbering_s2 = build_numbering(2, Some(CanonicalRewayah::Hafs), None, &raw_s2);
    let expected_255_ms = numbering_s2
        .entry_by_ayah(255)
        .expect("2:255")
        .timestamp_from_ms;

    // Path A: Explicit `attach_numbering_with_seek` immediately emits `SeekToMs` for 2:255!
    let mut studio_a = RepeatStudioController::new();
    let start_a = studio_a.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 255,
            to_ayah: 257,
            verse_repeat_count: 1,
            range_repeat_count: 2,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        None, // uncached surah — CDN timings not yet downloaded!
        true,
        Some(1_000),
    );
    assert_eq!(start_a, None);
    assert!(studio_a.snapshot().pending_initial_seek);

    let attach_action = studio_a.attach_numbering_with_seek(Arc::clone(&numbering_s2), Some(1_300));
    assert_eq!(
        attach_action,
        RepeatStudioAction::SeekToMs {
            position_ms: expected_255_ms,
            entry_ayah: 255,
        }
    );
    assert!(!studio_a.snapshot().pending_initial_seek);
    assert_eq!(
        studio_a.snapshot().pending_seek_target_ms,
        Some(expected_255_ms)
    );

    // Path B: Legacy `attach_numbering` followed by first `tick` at position 300 ms (ayah 1 /
    // basmala!) ALSO immediately emits `SeekToMs` to 2:255 instead of waiting 2 hours!
    let mut studio_b = RepeatStudioController::new();
    let _ = studio_b.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 255,
            to_ayah: 257,
            verse_repeat_count: 1,
            range_repeat_count: 2,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        None,
        true,
        Some(2_000),
    );
    assert!(studio_b.snapshot().pending_initial_seek);
    studio_b.attach_numbering(Arc::clone(&numbering_s2));
    assert!(studio_b.snapshot().pending_initial_seek);
    let first_tick = studio_b.tick(AudioSourceKind::Main, 300, Some(2_350), true);
    assert_eq!(
        first_tick,
        RepeatStudioAction::SeekToMs {
            position_ms: expected_255_ms,
            entry_ayah: 255,
        }
    );
    assert!(!studio_b.snapshot().pending_initial_seek);

    // Control: `from_ayah == 1` on an uncached surah does not seek on arrival
    // (avoids jumping past Basmala intro when surah playback naturally starts at 0 ms).
    let mut studio_c = RepeatStudioController::new();
    let _ = studio_c.start(
        RepeatStudioConfig {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 1,
            to_ayah: 3,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            mushaf_rewayah: RewayahId::Hafs,
            units: None,
        },
        None,
        true,
        Some(3_000),
    );
    // @ai-start
    assert!(studio_c.snapshot().pending_initial_seek);
    assert_eq!(
        studio_c.attach_numbering_with_seek(numbering_s2, Some(3_300)),
        RepeatStudioAction::None
    );
    assert_eq!(
        studio_c.tick(AudioSourceKind::Main, 200, Some(3_350), true),
        RepeatStudioAction::None
    );
    assert!(!studio_c.snapshot().pending_initial_seek);
    // @ai-end
}
