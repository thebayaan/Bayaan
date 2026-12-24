//! Repeat, range, navigation and offline cross-surah playback.

use super::*;

#[test]
fn basmala_verse_repeat_and_range_repeat_work_deterministically() {
    let mut ctrl = MushafPlaybackController::new();
    let start_fx = ctrl.start(
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://server8.mp3quran.net/afs".to_owned(),
            surah: 2,
            start_ayah: 1,
            range_start: Some(MushafVerseEndpoint { surah: 2, ayah: 1 }),
            range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 2 }),
            verse_repeat: 2,
            range_repeat: 2,
            rate: 1.25,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(sample_timings()),
    );
    assert!(
        start_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { .. }))
    );

    // @ai-start
    // The seek to verse 1 lands first.
    assert!(ctrl.tick(4_000).is_empty());
    assert!(ctrl.tick(4_100).is_empty());
    // @ai-end
    // Back in the Basmala intro before 4000ms
    let intro = ctrl.tick(1000);
    assert!(matches!(
        intro.first(),
        Some(MushafPlayerEffect::EmitBasmalaIntro { surah: 2 })
    ));

    // Exit basmala at 4100ms
    let exit_intro = ctrl.tick(4100);
    assert!(matches!(
        exit_intro.first(),
        Some(MushafPlayerEffect::EmitBasmalaIntro { surah: 0 })
    ));

    // Reach end of ayah 1 -> verse repeat seeks back to 4000ms
    let rep = ctrl.tick(8960);
    assert!(matches!(
        rep.first(),
        Some(MushafPlayerEffect::SeekToMs {
            position_ms: 4000,
            ayah: 1,
            ..
        })
    ));
}

#[test]
fn parses_cdn_json_formats() {
    let j = r#"{"ayahs":[{"ayah_number":2,"timestamp_from":5000,"timestamp_to":9000},{"ayah_number":1,"timestamp_from":1000,"timestamp_to":5000}]}"#;
    let parsed = parse_cdn_timestamps_json(j).expect("valid json");
    assert_eq!(parsed.len(), 2);
    assert_eq!(parsed[0].ayah, 1);
    assert_eq!(parsed[1].ayah, 2);

    let camel_vk = r#"{"timestamps":[{"verseKey":"1:2","timestampFrom":4200,"timestampTo":8100},{"ayahNumber":1,"from":0,"to":4200}]}"#;
    let parsed2 = parse_cdn_timestamps_json(camel_vk).expect("valid camelCase/verseKey json");
    assert_eq!(parsed2.len(), 2);
    assert_eq!(parsed2[0].ayah, 1);
    assert_eq!(parsed2[0].end_ms, 4200);
    assert_eq!(parsed2[1].ayah, 2);
    assert_eq!(parsed2[1].start_ms, 4200);
}

fn fatiha_timings() -> SurahTimings {
    (1..=7u16)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 4000,
            end_ms: u64::from(a) * 4000,
        })
        .collect()
}

#[test]
fn offline_cross_surah_transitions_consult_local_lookup_before_cdn() {
    let lookup = |rewayat_id: &str, surah: u16| -> Option<SurahTimings> {
        if rewayat_id != "hafs-1" {
            return None;
        }
        match surah {
            1 => Some(fatiha_timings()),
            2 => Some(sample_timings()),
            _ => None,
        }
    };

    let mut ctrl = MushafPlaybackController::new();
    let start_fx = ctrl.start_with_lookup(
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://server8.mp3quran.net/afs".to_owned(),
            surah: 1,
            start_ayah: 7,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        lookup,
    );
    assert!(
        !start_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
    );
    assert!(start_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 1,
            ayah: 7,
            seek_ms: 24_000,
            ..
        }
    )));

    // 1. next_verse from 1:7 -> 2:1 resolves offline with ZERO FetchTimestamps.
    let next_fx = ctrl.next_verse_with_lookup(lookup);
    assert!(
        !next_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. })),
        "offline next_verse must not emit FetchTimestamps when local timings exist"
    );
    assert!(next_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 2,
            ayah: 1,
            seek_ms: 4_000,
            ..
        }
    )));
    assert_eq!(ctrl.current_surah(), 2);
    assert_eq!(ctrl.current_ayah(), 1);

    // 2. previous_verse from 2:1 -> 1:7 resolves offline and seeks directly to ayah 7.
    let prev_fx = ctrl.previous_verse_with_lookup(lookup);
    assert!(
        !prev_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
    );
    assert!(prev_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 1,
            ayah: 7,
            seek_ms: 24_000,
            ..
        }
    )));

    // 3. on_surah_ended on Surah 1 -> Surah 2 resolves offline without FetchTimestamps.
    let end_fx = ctrl.on_surah_ended_with_lookup(lookup);
    assert!(
        !end_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
    );
    assert!(end_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 2,
            ayah: 1,
            ..
        }
    )));

    // 4. Surah 2 -> Surah 3 (missing locally) cleanly falls back to CDN FetchTimestamps.
    let cdn_fx = ctrl.on_surah_ended_with_lookup(lookup);
    assert!(
        cdn_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { surah: 3, .. }))
    );
    assert!(
        !cdn_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { .. }))
    );
}

#[test]
fn offline_cross_surah_range_repeat_loops_via_local_lookup() {
    let lookup = |_: &str, surah: u16| -> Option<SurahTimings> {
        match surah {
            1 => Some(fatiha_timings()),
            2 => Some(sample_timings()),
            _ => None,
        }
    };

    let mut ctrl = MushafPlaybackController::new();
    let _ = ctrl.start_with_lookup(
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://server8.mp3quran.net/afs".to_owned(),
            surah: 2,
            start_ayah: 2,
            range_start: Some(MushafVerseEndpoint { surah: 1, ayah: 6 }),
            range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 2 }),
            verse_repeat: 1,
            range_repeat: 2,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        lookup,
    );

    // Drain 2 settle ticks from initial seek to ayah 2 (start_ms = 9000)
    assert!(ctrl.tick_with_lookup(9000, lookup).is_empty());
    assert!(ctrl.tick_with_lookup(9200, lookup).is_empty());

    // Reaching end of 2:2 loops back across surah boundary to 1:6 OFFLINE (zero CDN fetch)!
    let loop_fx = ctrl.tick_with_lookup(14_960, lookup);
    assert!(
        !loop_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimestamps { .. }))
    );
    assert!(loop_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 1,
            ayah: 6,
            seek_ms: 20_000,
            ..
        }
    )));
    assert_eq!(ctrl.current_surah(), 1);
    assert_eq!(ctrl.current_ayah(), 6);
}

#[test]
fn split_hafs_verse_repeat_loops_full_span_and_manual_next_enforces_range_end() {
    // Bazzi 112 has 5 entries where Hafs 112:3 splits across entries 3..=4!
    let bazzi_112: SurahTimings = (1..=5u16)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 3_000 + 1_000,
            end_ms: u64::from(a) * 3_000 + 1_000,
        })
        .collect();

    let mut ctrl = MushafPlaybackController::new();
    let start_fx = ctrl.start(
        MushafPlaybackConfig {
            rewayat_id: "296".to_owned(),
            reciter_id: Some("reciter-296".to_owned()),
            reciter_name: "Bazzi Reciter".to_owned(),
            server_url: "https://cdn.example/296".to_owned(),
            surah: 112,
            start_ayah: 3,
            range_start: Some(MushafVerseEndpoint {
                surah: 112,
                ayah: 3,
            }),
            range_end: Some(MushafVerseEndpoint {
                surah: 112,
                ayah: 3,
            }),
            verse_repeat: 2,
            range_repeat: 2,
            rate: f32::NAN, // MINOR-2: NaN rate must fall back to 1.0
            reciter_rewayah_name: Some("Albizi A'n Ibn Katheer".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(bazzi_112),
    );
    assert_eq!(ctrl.rate(), 1.0);
    assert!(start_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 112,
            ayah: 3,
            reciter_id: Some(id),
            auto_play: true,
            ..
        } if id == "reciter-296"
    )));
    // Drain 2 settle ticks on entry 3 (start_ms = 7000, end_ms = 10000)
    assert!(ctrl.tick(7_000).is_empty());
    assert!(ctrl.tick(7_200).is_empty());

    // End of entry 3 (9960ms) MUST NOT loop yet (Hafs 112:3 spans entries 3..=4)!
    assert!(
        ctrl.tick(9_960).is_empty(),
        "entry 3 of split Hafs 112:3 must not trigger verse repeat before entry 4 completes"
    );
    // Advance into entry 4 (start_ms = 10000, end_ms = 13000) — verse_play_count stays 1!
    let move4 = ctrl.tick(10_500);
    assert!(matches!(
        move4.first(),
        Some(MushafPlayerEffect::EmitAyah { ayah: 4, .. })
    ));
    assert_eq!(ctrl.verse_play_count(), 1);

    // End of entry 4 (12960ms) NOW loops back to entry 3 (play_count 1 -> 2)!
    let loop_fx = ctrl.tick(12_960);
    assert!(matches!(
        loop_fx.first(),
        Some(MushafPlayerEffect::SeekToMs {
            position_ms: 7_000,
            surah: 112,
            ayah: 3,
        })
    ));
    assert_eq!(ctrl.verse_play_count(), 2);

    // Pass 2: drain settle ticks, advance 3 -> 4, verify play_count stays 2 (not reset to 1!)
    assert!(ctrl.tick(7_000).is_empty());
    assert!(ctrl.tick(7_200).is_empty());
    let _ = ctrl.tick(10_500);
    assert_eq!(ctrl.current_ayah(), 4);
    assert_eq!(ctrl.verse_play_count(), 2);

    // Manual Next at range_end (entry 4) respects range_repeat (loops back to entry 3, pass 1->2)!
    let next_loop = ctrl.next_verse();
    assert!(matches!(
        next_loop.first(),
        Some(MushafPlayerEffect::SeekToMs { ayah: 3, .. })
    ));
    assert_eq!(ctrl.range_play_count(), 2);
    // Step 3 -> 4, then Next on final pass stops cleanly instead of escaping to entry 5!
    let _ = ctrl.next_verse();
    assert_eq!(ctrl.current_ayah(), 4);
    let next_stop = ctrl.next_verse();
    assert!(
        next_stop
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::StopPlayer))
    );
    assert!(!ctrl.is_active());
}

#[test]
fn unknown_rewayah_is_never_coerced_to_hafs_and_step_back_warsh_fatiha_lands_on_entry_7() {
    // 1. Unknown/combined rewayah with non-Hafs entry count (5 != 4 for Surah 112) -> Disabled!
    let bazzi_5: SurahTimings = (1..=5u16)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 2_000,
            end_ms: u64::from(a) * 2_000,
        })
        .collect();
    let mut ctrl = MushafPlaybackController::new();
    let _ = ctrl.start(
        MushafPlaybackConfig {
            rewayat_id: "unknown-rw".to_owned(),
            reciter_id: None,
            reciter_name: "Combined".to_owned(),
            server_url: "https://cdn.example/u".to_owned(),
            surah: 112,
            start_ayah: 1,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Rowis and Rawh A'n Yakoob Al Hadrami".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(bazzi_5),
    );
    assert_eq!(ctrl.numbering_mode(), TimingNumberingMode::Disabled);

    // 2. MINOR-6: Stepping backward from Warsh 2:1 into Warsh Surah 1 in Warsh display mode
    //    lands on entry 7 (last Warsh verse), NOT entry 6 (start of split Hafs 1:7)!
    //    And paused cross-surah cue emits LoadSurahAudio { auto_play: false } with ZERO PausePlayer!
    let warsh_s1: SurahTimings = (1..=7u16)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 3_000,
            end_ms: u64::from(a) * 3_000,
        })
        .collect();
    let warsh_s2: SurahTimings = (1..=285u16)
        .map(|a| MushafAyahTiming {
            ayah: a,
            start_ms: u64::from(a - 1) * 1_000,
            end_ms: u64::from(a) * 1_000,
        })
        .collect();
    let lookup = |_: &str, s: u16| match s {
        1 => Some(warsh_s1.clone()),
        2 => Some(warsh_s2.clone()),
        _ => None,
    };
    let mut w = MushafPlaybackController::new();
    w.set_timing_set_class("14", Some(TimingSetClass::Riwayah));
    let _ = w.start_with_lookup(
        MushafPlaybackConfig {
            rewayat_id: "14".to_owned(),
            reciter_id: Some("warsh-reciter".to_owned()),
            reciter_name: "Warsh Qari".to_owned(),
            server_url: "https://cdn.example/14".to_owned(),
            surah: 2,
            start_ayah: 1,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: RewayahId::Warsh,
            start_unit: None,
            range_units: None,
        },
        lookup,
    );
    let _ = w.pause();
    let back_fx = w.previous_verse_with_lookup(lookup);
    assert_eq!(w.current_surah(), 1);
    assert_eq!(w.current_ayah(), 7);
    assert!(w.is_paused());
    assert!(back_fx.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::LoadSurahAudio {
            surah: 1,
            ayah: 7,
            auto_play: false,
            ..
        }
    )));
    assert!(
        !back_fx
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::PausePlayer))
    );

    // NaN rate guard in set_rate
    let _ = w.set_rate(f32::NAN);
    assert_eq!(w.rate(), 1.0);
}

#[test]
fn previous_verse_enforces_range_start_partial_catalog_vote_and_stale_seek_settle() {
    // 1. MINOR-6: previous_verse_with_lookup clamps at range_start (single-surah & cross-surah)
    let lookup = |_: &str, surah: u16| match surah {
        1 => Some(fatiha_timings()),
        2 => Some(sample_timings()),
        _ => None,
    };
    let mut ctrl = MushafPlaybackController::new();
    let _ = ctrl.start_with_lookup(
        MushafPlaybackConfig {
            rewayat_id: "hafs-1".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/hafs".to_owned(),
            surah: 2,
            start_ayah: 2,
            range_start: Some(MushafVerseEndpoint { surah: 2, ayah: 1 }),
            range_end: Some(MushafVerseEndpoint { surah: 2, ayah: 3 }),
            verse_repeat: 2,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        lookup,
    );
    // Step back 2:2 -> 2:1 (allowed inside range 2:1..=2:3)
    let p1 = ctrl.previous_verse_with_lookup(lookup);
    assert_eq!(ctrl.current_surah(), 2);
    assert_eq!(ctrl.current_ayah(), 1);
    assert!(p1.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::SeekToMs {
            surah: 2,
            ayah: 1,
            ..
        }
    )));
    // Step back again at 2:1 -> MUST clamp to 2:1, NEVER escaping to Surah 1!
    let p2 = ctrl.previous_verse_with_lookup(lookup);
    assert_eq!(ctrl.current_surah(), 2);
    assert_eq!(ctrl.current_ayah(), 1);
    assert!(
        !p2.iter()
            .any(|e| matches!(e, MushafPlayerEffect::LoadSurahAudio { surah: 1, .. })),
        "previous_verse must never escape before range_start into Surah 1"
    );
    assert!(p2.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::SeekToMs {
            surah: 2,
            ayah: 1,
            ..
        }
    )));

    // 2. MAJOR-3: 2,000 ms (40-tick) stale pre-seek frame immunity in MushafPlaybackController
    // Drain target-landed settle ticks on 2:1 (4000..9000ms)
    assert!(ctrl.tick(4_000).is_empty());
    assert!(ctrl.tick(4_100).is_empty());
    // End of 2:1 pass 1 -> seeks back to 4000ms (verse_play_count 1 -> 2)
    let loop1 = ctrl.tick(8_960);
    assert!(matches!(
        loop1.first(),
        Some(MushafPlayerEffect::SeekToMs {
            position_ms: 4_000,
            ayah: 1,
            ..
        })
    ));
    assert_eq!(ctrl.verse_play_count(), 2);
    // 20 stale pre-seek ticks far from 4000ms (8980..9180ms = 1,000ms of HTTP seek latency)
    // MUST all be ignored without advancing ayah or corrupting play count!
    for i in 1..=20u64 {
        assert!(
            ctrl.tick(8_970 + i * 10).is_empty(),
            "stale pre-seek frame {i} must not advance or burn verse repeat"
        );
    }
    assert_eq!(ctrl.current_ayah(), 1);
    assert_eq!(ctrl.verse_play_count(), 2);

    // 3. MAJOR-4: Partial reciter `available_surahs` filters FetchTimingVoteSamples
    let mut partial = MushafPlaybackController::new();
    partial.set_available_surahs("warsh-partial", Some(vec![1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));
    let fx = partial.start(
        MushafPlaybackConfig {
            rewayat_id: "warsh-partial".to_owned(),
            reciter_id: Some("p1".to_owned()),
            reciter_name: "Partial Warsh".to_owned(),
            server_url: "https://cdn.example/wp".to_owned(),
            surah: 1,
            start_ayah: 1,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: RewayahId::Warsh,
            start_unit: None,
            range_units: None,
        },
        Some(fatiha_timings()),
    );
    let vote_surahs = fx.iter().find_map(|e| match e {
        MushafPlayerEffect::FetchTimingVoteSamples { surahs, .. } => Some(surahs.clone()),
        _ => None,
    });
    let surahs = vote_surahs.expect("must emit filtered FetchTimingVoteSamples");
    assert!(!surahs.is_empty());
    assert!(
        surahs.iter().all(|s| (1..=10).contains(s)),
        "partial reciter vote samples {surahs:?} must only include catalog surahs 1..=10"
    );
    assert!(
        !surahs.contains(&106) && !surahs.contains(&107),
        "unavailable surahs 106/107 must be skipped"
    );

    // 4. Partial reciter with ZERO discriminating surahs finalizes immediately as Disabled (no empty vote!)
    let mut zero_disc = MushafPlaybackController::new();
    zero_disc.set_available_surahs("warsh-tiny", Some(vec![1, 112]));
    let fx_tiny = zero_disc.start(
        MushafPlaybackConfig {
            rewayat_id: "warsh-tiny".to_owned(),
            reciter_id: Some("p2".to_owned()),
            reciter_name: "Tiny Warsh".to_owned(),
            server_url: "https://cdn.example/wt".to_owned(),
            surah: 1,
            start_ayah: 1,
            range_start: None,
            range_end: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: RewayahId::Warsh,
            start_unit: None,
            range_units: None,
        },
        Some(fatiha_timings()),
    );
    assert!(
        !fx_tiny
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::FetchTimingVoteSamples { .. })),
        "zero discriminating surahs must never emit an empty FetchTimingVoteSamples"
    );
    assert_eq!(zero_disc.numbering_mode(), TimingNumberingMode::Disabled);
}

#[test]
fn major2_short_ayah_450ms_and_541ms_do_not_burn_mushaf_repeat_on_stale_ticks() {
    let short_timings = vec![
        MushafAyahTiming {
            ayah: 1,
            start_ms: 140,
            end_ms: 590, // 450 ms
        },
        MushafAyahTiming {
            ayah: 2,
            start_ms: 590,
            end_ms: 3_500,
        },
    ];
    let mut ctrl = MushafPlaybackController::new();
    let _ = ctrl.start(
        MushafPlaybackConfig {
            rewayat_id: "hafs-short".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/afs".to_owned(),
            surah: 20,
            start_ayah: 1,
            range_start: Some(MushafVerseEndpoint { surah: 20, ayah: 1 }),
            range_end: Some(MushafVerseEndpoint { surah: 20, ayah: 1 }),
            verse_repeat: 3,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(short_timings),
    );
    // @ai-start
    // The seek to verse 1 lands first.
    assert!(ctrl.tick(145).is_empty());
    assert!(ctrl.tick(195).is_empty());
    // @ai-end
    // Pass 1 end at 535 ms -> seeks back to 140 ms (verse_play_count 1 -> 2).
    let rep1 = ctrl.tick(535);
    assert!(matches!(
        rep1.first(),
        Some(MushafPlayerEffect::SeekToMs {
            position_ms: 140,
            ayah: 1,
            ..
        })
    ));
    assert_eq!(ctrl.verse_play_count(), 2);

    // Stale pre-seek ticks (`545, 560, 575, 585 ms`) MUST NOT drain settle or burn pass 2!
    for stale in [545u64, 560, 575, 585, 610] {
        assert!(
            ctrl.tick(stale).is_empty(),
            "stale pre-seek {stale}ms on 450ms ayah must not double-trigger"
        );
        assert_eq!(ctrl.verse_play_count(), 2);
        assert!(ctrl.is_active());
    }

    // Land on pass 2 (2 landed ticks near 140 ms) -> plays pass 2 -> triggers pass 3!
    assert!(ctrl.tick(145).is_empty());
    assert!(ctrl.tick(195).is_empty());
    let rep2 = ctrl.tick(535);
    assert!(matches!(
        rep2.first(),
        Some(MushafPlayerEffect::SeekToMs {
            position_ms: 140,
            ayah: 1,
            ..
        })
    ));
    assert_eq!(ctrl.verse_play_count(), 3);
    assert!(ctrl.tick(145).is_empty());
    assert!(ctrl.tick(195).is_empty());
    let done = ctrl.tick(535);
    assert!(
        done.iter()
            .any(|e| matches!(e, MushafPlayerEffect::StopPlayer))
    );
    assert!(!ctrl.is_active());
}

#[test]
fn major3_on_surah_ended_after_external_pause_resets_paused_for_final_verse_and_range_repeat() {
    // Case A: Final-verse repeat on Surah 1:7 after external pause raced EOF!
    let mut ctrl_verse = MushafPlaybackController::new();
    let _ = ctrl_verse.start(
        MushafPlaybackConfig {
            rewayat_id: "hafs-eof".to_owned(),
            reciter_id: Some("alafasy".to_owned()),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/afs".to_owned(),
            surah: 1,
            start_ayah: 7,
            range_start: None,
            range_end: None,
            verse_repeat: 2,
            range_repeat: 1,
            rate: 1.25,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: RewayahId::Hafs,
            start_unit: None,
            range_units: None,
        },
        Some(fatiha_timings()),
    );
    // Simulate AVFoundation KVO `timeControlStatus == .paused` arriving before didPlayToEndTime.
    let _ = ctrl_verse.on_external_pause();
    assert!(ctrl_verse.is_paused());

    let fx_verse = ctrl_verse.on_surah_ended();
    assert!(
        !ctrl_verse.is_paused(),
        "final-verse EOF repeat must clear self.paused so verse tracking stays live"
    );
    assert!(fx_verse.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::SeekToMs {
            surah: 1,
            ayah: 7,
            ..
        }
    )));
    assert!(
        fx_verse
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::ResumePlayer))
    );
    assert!(fx_verse.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::EmitState {
            playback_state,
            surah: 1,
            ayah: 7,
        } if playback_state == "playing"
    )));
    // Confirm verse tracking ticks work normally after EOF resume (not frozen by `self.paused`)!
    assert!(ctrl_verse.tick(24_050).is_empty());
    assert!(ctrl_verse.tick(24_200).is_empty());
    assert_eq!(ctrl_verse.current_ayah(), 7);

    // Case B: Same-surah range repeat (1:5..=1:7) ending at EOF after external pause!
    let mut ctrl_range = MushafPlaybackController::new();
    let _ = ctrl_range.start(
        MushafPlaybackConfig {
            rewayat_id: "hafs-eof".to_owned(),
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
        Some(fatiha_timings()),
    );
    let _ = ctrl_range.on_external_pause();
    assert!(ctrl_range.is_paused());

    let fx_range = ctrl_range.on_surah_ended();
    assert!(
        !ctrl_range.is_paused(),
        "same-surah EOF range repeat must clear self.paused so verse tracking stays live"
    );
    assert_eq!(ctrl_range.current_ayah(), 5);
    assert!(fx_range.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::SeekToMs {
            surah: 1,
            ayah: 5,
            ..
        }
    )));
    assert!(
        fx_range
            .iter()
            .any(|e| matches!(e, MushafPlayerEffect::ResumePlayer))
    );
    assert!(fx_range.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::EmitState {
            playback_state,
            surah: 1,
            ayah: 5,
        } if playback_state == "playing"
    )));
    // Drain settle on 1:5 (16,000..20,000) and verify tick advances cleanly to 1:6!
    assert!(ctrl_range.tick(16_050).is_empty());
    assert!(ctrl_range.tick(16_200).is_empty());
    let advance = ctrl_range.tick(20_500);
    assert!(advance.iter().any(|e| matches!(
        e,
        MushafPlayerEffect::EmitAyah {
            surah: 1,
            ayah: 6,
            ..
        }
    )));
}
