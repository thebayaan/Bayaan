// @ai-generated
//! Which verse timings are used, and their numbering.

use super::*;

#[test]
fn ffi_offline_cross_surah_mushaf_checks_timestamps_v5_and_bundled_db_before_cdn() {
    let dir = TempDir::new("offline_cross_surah");
    let user_db_path = dir.path().join("bayaan_user.db");
    let bundled_ts_path = dir.path().join("timestamps.db");
    create_bundled_timestamps_db(&bundled_ts_path);

    let cfg = BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        timestamps_db_path: Some(bundled_ts_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    };
    let engine = BayaanEngine::new(cfg).expect("engine new");

    // 1. Seed Surah 112 ONLY into local `timestamps_v5.db` (Surahs 113 & 114 live in bundled `timestamps.db`!)
    let cached_rows = engine
        .timestamps_cache_surah_json(
            "bundled-1".to_owned(),
            112,
            make_surah_json(112, 4),
            "r2".to_owned(),
        )
        .expect("cache surah 112 into timestamps_v5.db");
    assert_eq!(cached_rows, 4);
    assert!(engine.timestamps_is_surah_cached_locally("bundled-1".to_owned(), 112));
    assert!(engine.timestamps_is_surah_cached_locally("bundled-1".to_owned(), 113));
    assert!(engine.timestamps_is_surah_cached_locally("bundled-1".to_owned(), 114));
    assert!(!engine.timestamps_is_surah_cached_locally("bundled-1".to_owned(), 111));

    // 2. Start Mushaf on 112:4 (from `timestamps_v5.db`) -> ZERO CDN FetchTimestamps!
    let t_start = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "bundled-1".to_owned(),
            reciter_name: "Bundled Hafs".to_owned(),
            server_url: "https://cdn.thebayaan.com/audio/bundled-1".to_owned(),
            surah: 112,
            start_ayah: 4,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("reciter-bundled-1".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("mushaf start 112:4");
    assert_eq!(t_start.mushaf_state.current_surah, 112);
    assert_eq!(t_start.mushaf_state.current_ayah, 4);
    assert!(t_start.mushaf_state.has_timestamps);
    assert!(!t_start.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 3. `mushaf_player_next_verse` crosses 112:4 -> 113:1 via bundled `timestamps.db` with ZERO CDN!
    let t_next = engine
        .mushaf_player_next_verse()
        .expect("next 112:4->113:1");
    assert_eq!(t_next.mushaf_state.current_surah, 113);
    assert_eq!(t_next.mushaf_state.current_ayah, 1);
    assert!(t_next.mushaf_state.has_timestamps);
    assert!(!t_next.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // @ai-start
    // 4. `mushaf_player_previous_verse` stays on 113:1: Previous does not leave the surah.
    let t_prev = engine
        .mushaf_player_previous_verse()
        .expect("previous on 113:1");
    assert_eq!(t_prev.mushaf_state.current_surah, 113);
    assert_eq!(t_prev.mushaf_state.current_ayah, 1);
    assert!(
        !t_prev
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::MushafPlayer { .. }))
    );
    // @ai-end

    // 5. `mushaf_player_on_surah_ended` crosses 113 -> 114 completely offline with ZERO CDN!
    let t_end_113 = engine
        .mushaf_player_on_surah_ended()
        .expect("surah ended 113->114");
    assert_eq!(t_end_113.mushaf_state.current_surah, 114);
    assert!(!t_end_113.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 6. Providing CDN JSON for surah 111 caches it into `timestamps_v5.db` so later offline starts need ZERO CDN!
    let t_cdn_start = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "bundled-1".to_owned(),
            reciter_name: "Bundled Hafs".to_owned(),
            server_url: "https://cdn.thebayaan.com/audio/bundled-1".to_owned(),
            surah: 111,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: None,
            reciter_id: Some("reciter-bundled-1".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start uncached 111");
    assert!(t_cdn_start.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { surah: 111, .. }
        }
    )));
    let t_provided = engine
        .mushaf_player_provide_timestamps_json("bundled-1".to_owned(), 111, make_surah_json(111, 5))
        .expect("provide cdn json");
    assert!(t_provided.mushaf_state.has_timestamps);
    assert!(engine.timestamps_is_surah_cached_locally("bundled-1".to_owned(), 111));
}

#[test]
fn ffi_timing_numbering_service_warsh_bazzi_preroll_and_persisted_rewayah_memory() {
    let dir = TempDir::new("timing_numbering_ffi");
    let user_db_path = dir.path().join("bayaan_user.db");

    {
        let engine = BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
            ..BayaanEngineConfig::default()
        })
        .expect("engine open 1");

        // Cache all Warsh-14 sample surahs + Fatiha into local `timestamps_v5.db`
        for s in [1u16, 2, 96, 99, 101, 106, 107, 112] {
            let json = read_fixture_json("warsh-14", s);
            let count = engine
                .timestamps_cache_surah_json("14".to_owned(), s, json, "r2".to_owned())
                .expect("cache warsh-14");
            assert!(count > 0);
        }
        // Cache Bazzi 112 (5 ayahs!) and Hafs-preroll 112 (ayah 0 pre-roll!)
        let bazzi_json = read_fixture_json("bazzi-296", 112);
        assert_eq!(
            engine
                .timestamps_cache_surah_json("296".to_owned(), 112, bazzi_json, "r2".to_owned())
                .expect("cache bazzi 112"),
            5
        );
        let preroll_json = read_fixture_json("hafs-preroll", 112);
        let preroll_count = engine
            .timestamps_cache_surah_json(
                "hafs-preroll".to_owned(),
                112,
                preroll_json,
                "r2".to_owned(),
            )
            .expect("cache preroll 112");
        assert_eq!(preroll_count, 5); // ayah 0 + ayahs 1..=4!

        // Raw timings preserve ayah == 0 and Bazzi 112:5!
        let raw_bazzi = engine
            .timestamps_raw_for_surah("296".to_owned(), 112)
            .expect("raw bazzi");
        assert_eq!(raw_bazzi.len(), 5);
        assert_eq!(raw_bazzi[4].ayah, 5);
        let raw_preroll = engine
            .timestamps_raw_for_surah("hafs-preroll".to_owned(), 112)
            .expect("raw preroll");
        assert_eq!(raw_preroll[0].ayah, 0);
        assert!(engine.timing_is_in_basmala_intro(
            112,
            raw_preroll.clone(),
            raw_preroll[0].timestamp_from_ms + 250
        ));

        // Remember Warsh for rewayat "14" -> persists into UserDb `"timing-set-rewayah"`!
        assert_eq!(
            engine
                .timing_remember_rewayah("14".to_owned(), "Warsh A'n Nafi'".to_owned())
                .expect("remember warsh"),
            Some("warsh".to_owned())
        );

        // Discriminating sample surahs for Warsh (shortest Hafs verse count first)
        assert_eq!(
            engine.timing_discriminating_sample_surahs(RewayahId::Warsh),
            vec![106, 107, 99, 101, 96]
        );

        // Resolve Warsh-14 Surah 1 (ambiguous 7 == 7) -> votes over local DB -> Riwayah!
        let s1_map = engine
            .timing_resolve_surah_numbering(
                "14".to_owned(),
                1,
                read_fixture_json("warsh-14", 1),
                None, // resolved from remembered `timing-set-rewayah`!
                RewayahId::Hafs,
            )
            .expect("resolve warsh-14 s1");
        assert_eq!(s1_map.mode, FfiTimingNumberingMode::Riwayah);
        assert_eq!(s1_map.reciter_rewayah_slug.as_deref(), Some("warsh"));
        assert!(!s1_map.needs_set_class); // @ai The stored samples settled the vote.
        assert_eq!(
            engine.timing_known_set_class("14".to_owned(), None),
            Some(FfiTimingSetClass::Riwayah)
        );
        // Fatiha 1:1 nearest-reciter-verse fallback -> entry 1
        let start_1_1 = engine
            .timing_start_entry_for_hafs_ayah("14".to_owned(), 1, 1, None)
            .expect("start 1:1")
            .expect("some start 1:1");
        assert_eq!(start_1_1.ayah, 1);

        // Bazzi 112:3 splits across entry 3..=4!
        let bazzi_range = engine
            .timing_entry_range_for_hafs_ayah("296".to_owned(), 112, 3, Some("Al-Bazzi".to_owned()))
            .expect("bazzi 112:3 range");
        assert_eq!(
            bazzi_range,
            Some(FfiEntryAyahRange {
                start_entry_ayah: 3,
                end_entry_ayah: 4,
            })
        );

        // O(log n) ayah lookup on Warsh-14 Surah 2 entry 1 merges Hafs 2:1-2!
        let w14_s2_raw = engine
            .timestamps_raw_for_surah("14".to_owned(), 2)
            .expect("raw w14 s2");
        let e1 = w14_s2_raw
            .iter()
            .find(|r| r.ayah == 1)
            .expect("warsh s2 entry 1");
        let mid = e1.timestamp_from_ms + (e1.timestamp_to_ms - e1.timestamp_from_ms) / 2;
        let tracked = engine
            .timing_lookup_ayah_at_position("14".to_owned(), 2, mid, None, RewayahId::Hafs)
            .expect("lookup warsh s2 e1")
            .expect("matched");
        assert_eq!(tracked.hafs_keys, vec!["2:1", "2:2"]);
        assert_eq!(tracked.display_label.as_deref(), Some("2:1-2"));

        // Hafs-to-Rewayah mapping helper (Hafs 1:7 -> Warsh unit keys 1:6 & 1:7)
        let hafs_s1 = vec![FfiAyahTiming {
            verse_key: VerseKey { surah: 1, ayah: 7 },
            timestamp_from_ms: 20_000,
            timestamp_to_ms: 28_000,
            duration_ms: 8_000,
        }];
        let mapped = engine
            .timing_map_hafs_to_rewayah(RewayahId::Warsh, 1, hafs_s1)
            .expect("map hafs->warsh");
        assert_eq!(mapped.entries[0].unit_keys, vec!["1:6", "1:7"]);

        // O(log n) word lookup
        let word_hit = engine
            .timing_lookup_word_at_position(
                vec![
                    FfiWordTimingSegment {
                        word_position: 1,
                        timestamp_from_ms: 100,
                        timestamp_to_ms: 500,
                    },
                    FfiWordTimingSegment {
                        word_position: 2,
                        timestamp_from_ms: 500,
                        timestamp_to_ms: 1100,
                    },
                ],
                750,
            )
            .expect("word hit");
        assert_eq!(word_hit.word_position, 2);
    }

    // Reopen BayaanEngine on the same UserDb -> `"timing-set-rewayah"` memory MUST survive restart!
    let reopened = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("engine reopen 2");
    assert_eq!(
        reopened.timing_get_remembered_rewayah("14".to_owned()),
        Some("warsh".to_owned())
    );
}

#[test]
fn ffi_repair_r1_regressions_cold_vote_rn_guard_freshness_preroll_and_buffering() {
    let dir = TempDir::new("m4_repair_r1");
    let user_db_path = dir.path().join("bayaan_user.db");
    let rn_dir = dir.path().join("rn_sqlite");
    fs::create_dir_all(&rn_dir).expect("mkdir rn_sqlite");

    // Seed RN `timestamps_v5.db` with:
    //  - Partial uncommitted surah (rewayat "partial-rn", surah 112) -> NO `cached_surahs` row!
    //  - Committed surah with ayah == 0 pre-roll (rewayat "rn-preroll", surah 112, data_version=1 stale)
    {
        let conn = Connection::open(rn_dir.join("timestamps_v5.db")).expect("create rn ts db");
        conn.execute_batch(
            "CREATE TABLE ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from INTEGER NOT NULL,
                timestamp_to INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
             );
             CREATE TABLE cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at INTEGER NOT NULL,
                data_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (rewayat_id, surah_number)
             );
             INSERT INTO ayah_timestamps VALUES ('partial-rn', 112, 1, 0, 3000, 3000);
             INSERT INTO ayah_timestamps VALUES
                ('rn-preroll', 112, 0, 0, 2500, 2500),
                ('rn-preroll', 112, 1, 2500, 6000, 3500),
                ('rn-preroll', 112, 2, 6000, 9000, 3000),
                ('rn-preroll', 112, 3, 9000, 12000, 3000),
                ('rn-preroll', 112, 4, 12000, 15000, 3000);
             INSERT INTO cached_surahs VALUES ('rn-preroll', 112, 'r2', 1700000000000, 1);",
        )
        .expect("seed rn timestamps_v5.db");
    }

    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("engine new");

    // Configure RN SQLite dir (uses pooled read-only LocalTimestampCacheDb handle!)
    #[allow(deprecated)]
    engine
        .configure_rn_sqlite_dir(rn_dir.to_string_lossy().into_owned())
        .expect("configure rn dir");

    // 1. MAJOR-2: Partial uncommitted surah in RN timestamps_v5.db MUST be rejected!
    assert!(
        !engine.timestamps_is_surah_cached_locally("partial-rn".to_owned(), 112),
        "partial write missing cached_surahs must never bypass atomic guard"
    );
    assert!(
        engine
            .timestamps_raw_for_surah("partial-rn".to_owned(), 112)
            .expect("raw partial")
            .is_empty()
    );

    // 2. MAJOR-2 + BLOCKER-4: Committed RN surah preserves ayah==0 pre-roll, exposes stale data_version=1,
    //    and `timing_track_position_cached` returns in_basmala_intro=true, active_ayah=None during ayah==0!
    let stale_status = engine.timestamps_local_surah_status("rn-preroll".to_owned(), 112);
    assert!(stale_status.is_cached);
    assert!(!stale_status.is_fresh);
    assert_eq!(stale_status.data_version, 1);
    assert!(!engine.timestamps_is_surah_fresh_locally("rn-preroll".to_owned(), 112));

    let raw_rn = engine
        .timestamps_raw_for_surah("rn-preroll".to_owned(), 112)
        .expect("raw rn preroll");
    assert_eq!(raw_rn.len(), 5);
    assert_eq!(raw_rn[0].ayah, 0);

    let intro_pos = engine
        .timing_track_position_cached(
            "rn-preroll".to_owned(),
            112,
            1_000,
            Some("Hafs A'n Assem".to_owned()),
            RewayahId::Hafs,
        )
        .expect("track preroll");
    assert!(intro_pos.in_basmala_intro);
    assert!(intro_pos.active_ayah.is_none());
    assert!(
        engine
            .timing_lookup_ayah_at_position(
                "rn-preroll".to_owned(),
                112,
                1_000,
                Some("Hafs A'n Assem".to_owned()),
                RewayahId::Hafs,
            )
            .expect("lookup preroll")
            .is_none(),
        "ayah==0 Basmala pre-roll must return None from timing_lookup_ayah_at_position"
    );

    // Upgrading to v2 via timestamps_cache_surah_json flips is_fresh == true immediately!
    let _ = engine
        .timestamps_cache_surah_json(
            "rn-preroll".to_owned(),
            112,
            read_fixture_json("hafs-preroll", 112),
            "r2".to_owned(),
        )
        .expect("upgrade v2");
    assert!(engine.timestamps_is_surah_fresh_locally("rn-preroll".to_owned(), 112));

    // BLOCKER-4: Disabled corrupt surah (`doori-269/067.json`) resolves offline via
    // `timing_resolve_local_surah_numbering` to Disabled and `timing_track_position_cached` returns None!
    let _ = engine
        .timestamps_cache_surah_json(
            "269".to_owned(),
            67,
            read_fixture_json("doori-269", 67),
            "r2".to_owned(),
        )
        .expect("cache doori 67");
    let doori_map = engine
        .timing_resolve_local_surah_numbering(
            "269".to_owned(),
            67,
            Some("Aldori A'n Abi Amr".to_owned()),
            RewayahId::Hafs,
        )
        .expect("local doori map")
        .expect("some doori map");
    assert_eq!(doori_map.mode, FfiTimingNumberingMode::Disabled);
    let doori_track = engine
        .timing_track_position_cached(
            "269".to_owned(),
            67,
            5_000,
            Some("Aldori A'n Abi Amr".to_owned()),
            RewayahId::Hafs,
        )
        .expect("track doori 67");
    assert_eq!(doori_track.mode, FfiTimingNumberingMode::Disabled);
    assert!(!doori_track.in_basmala_intro);
    assert!(doori_track.active_ayah.is_none());

    // 3. MAJOR-1: Cold-cache Warsh-14 Surah 2 MUST NOT poison the 5-minute set-vote cooldown!
    let _ = engine
        .timestamps_cache_surah_json(
            "14".to_owned(),
            2,
            read_fixture_json("warsh-14", 2),
            "r2".to_owned(),
        )
        .expect("cache warsh-14 s2");
    let t_s2 = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "14".to_owned(),
            reciter_name: "Warsh 14".to_owned(),
            server_url: "https://cdn.example/14".to_owned(),
            surah: 2,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("warsh-reciter-14".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start warsh s2 cold");
    assert_eq!(
        t_s2.mushaf_state.numbering_mode,
        FfiTimingNumberingMode::Riwayah
    );
    assert_eq!(
        t_s2.mushaf_state.reciter_id.as_deref(),
        Some("warsh-reciter-14")
    );
    assert!(t_s2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::LoadSurahAudio {
                reciter_id: Some(id),
                auto_play: true,
                ..
            }
        } if id == "warsh-reciter-14"
    )));
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        None,
        "Surah 2 (285 entries) does not need set-level vote and must NOT poison retry cooldown"
    );

    // Cold-cache Warsh-14 Surah 1 emits FetchTimingVoteSamples -> caching samples + completing vote activates Riwayah!
    let _ = engine
        .timestamps_cache_surah_json(
            "14".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache warsh-14 s1");
    let t_s1_wait = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "14".to_owned(),
            reciter_name: "Warsh 14".to_owned(),
            server_url: "https://cdn.example/14".to_owned(),
            surah: 1,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Warsh A'n Nafi'".to_owned()),
            mushaf_rewayah: Some(RewayahId::Warsh),
            reciter_id: Some("warsh-reciter-14".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start warsh s1 cold");
    assert!(t_s1_wait.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimingVoteSamples { surahs, .. }
        } if surahs == &vec![106, 107, 99, 101, 96]
    )));
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        None,
        "awaiting CDN sample surahs must not poison retry cooldown"
    );
    for s in [106u16, 107, 99, 101, 96] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14".to_owned(),
                s,
                read_fixture_json("warsh-14", s),
                "r2".to_owned(),
            )
            .expect("cache sample");
    }
    let t_s1_done = engine
        .mushaf_player_complete_timing_vote("14".to_owned(), false)
        .expect("complete vote");
    assert_eq!(
        t_s1_done.mushaf_state.numbering_mode,
        FfiTimingNumberingMode::Riwayah
    );
    assert!(t_s1_done.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::LoadSurahAudio {
                surah: 1,
                auto_play: true,
                ..
            }
        }
    )));
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        Some(FfiTimingSetClass::Riwayah)
    );

    // 4. BLOCKER-3 + MAJOR-4 + MINOR-3: Monotonic transition_seq, buffering, external pause, clear_up_next
    let snap_before = engine.audio_unified_snapshot().expect("snap before");
    let t_q = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![
                make_track("q1", "Al-Fatihah", 1, Some("hafs")),
                make_track("q2", "Al-Baqarah", 2, Some("hafs")),
                make_track("q3", "Ali 'Imran", 3, Some("hafs")),
            ],
            0,
            true,
        )
        .expect("load main q");
    assert!(t_q.transition_seq > snap_before.transition_seq);
    let t_ready = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, 45_000)
        .expect("track ready");
    assert!(t_ready.transition_seq > t_q.transition_seq);
    let t_pos = engine
        .audio_unified_sync_position_ms(AudioSourceKind::Main, 5_000)
        .expect("sync pos");
    assert_eq!(
        t_pos.transition_seq, t_ready.transition_seq,
        "position sync must not advance transition_seq"
    );
    let t_buf = engine
        .audio_unified_on_buffering(AudioSourceKind::Main, true)
        .expect("buffering on");
    assert_eq!(t_buf.playback_state.status, PlaybackStatus::Buffering);
    assert!(t_buf.transition_seq > t_ready.transition_seq);
    let t_ext_pause = engine
        .audio_unified_on_external_pause(AudioSourceKind::Main)
        .expect("external pause");
    assert_eq!(t_ext_pause.playback_state.status, PlaybackStatus::Paused);
    let _ = engine
        .audio_queue_clear_up_next(AudioSourceKind::Main)
        .expect("clear up next");
    let q_snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("q snap");
    assert_eq!(q_snap.tracks.len(), 1);
    assert_eq!(q_snap.tracks[0].id, "q1");

    // 5. MAJOR-5.2: Remembered numeric rewayat_id resolves cleanly without spurious Hafs fallback toast!
    let _ = engine
        .timing_remember_rewayah("101".to_owned(), "Hafs A'n Assem".to_owned())
        .expect("remember 101");
    let res_101 = engine.audio_resolve_track_rewayah(None, Some("101".to_owned()), true);
    assert_eq!(res_101.rewayah, RewayahId::Hafs);
    assert!(!res_101.is_fallback);
}
