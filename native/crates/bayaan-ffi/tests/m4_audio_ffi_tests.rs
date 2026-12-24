#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};
use std::thread;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, BayaanEngineObserver, FfiAdhkarItemSpec, FfiAmbientSoundId,
    FfiAudioChannel, FfiAudioEffect, FfiAudioNoticeKind, FfiAudioSessionMode, FfiAyahTiming,
    FfiEngineEvent, FfiEntryAyahRange, FfiMushafPlaybackRequest, FfiMushafPlayerEffect,
    FfiRawAyahTiming, FfiRepeatStudioRequest, FfiSleepTimerMode, FfiTimingNumberingMode,
    FfiTimingSetClass, FfiUnifiedAudioEffect, FfiWordTimingSegment,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, PlaybackStatus, PlayerCommand, RepeatMode, RewayahId, VerseKey,
};
use rusqlite::Connection;

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(prefix: &str) -> Self {
        static SEQ: AtomicU64 = AtomicU64::new(0);
        let id = SEQ.fetch_add(1, Ordering::Relaxed);
        let path =
            std::env::temp_dir().join(format!("bayaan_ffi_{prefix}_{}_{}", std::process::id(), id));
        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).expect("create temp dir");
        Self { path }
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn timing_fixtures_root() -> PathBuf {
    if let Ok(dir) = std::env::var("M4_FIXTURES_DIR") {
        let p = PathBuf::from(dir);
        let sub = p.join("timings");
        if sub.is_dir() {
            return sub;
        }
        if p.is_dir() {
            return p;
        }
    }
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .expect("crates dir")
        .join("bayaan-audio")
        .join("tests")
        .join("fixtures")
        .join("timings")
}

fn read_fixture_json(set_dir: &str, surah: u16) -> String {
    let path = timing_fixtures_root()
        .join(set_dir)
        .join(format!("{surah:03}.json"));
    fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("failed to read fixture {}: {e}", path.display()))
}

fn make_surah_json(surah: u16, ayahs: u16) -> String {
    let entries: Vec<String> = (1..=ayahs)
        .map(|a| {
            let from = u64::from(a - 1) * 4_000 + 1_000;
            let to = u64::from(a) * 4_000 + 1_000;
            format!(
                r#"{{"surah_number":{surah},"ayah_number":{a},"timestamp_from":{from},"timestamp_to":{to},"duration":4000}}"#
            )
        })
        .collect();
    format!("[{}]", entries.join(","))
}

fn make_track(id: &str, title: &str, surah: u16, rewayah: Option<&str>) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source: AudioSourceKind::Main,
        title: title.to_owned(),
        subtitle: "Alafasy".to_owned(),
        artist: "Mishary Alafasy".to_owned(),
        url: format!("https://cdn.thebayaan.com/audio/{surah:03}.mp3"),
        local_path: None,
        artwork_url: Some("https://cdn.thebayaan.com/art/alafasy.jpg".to_owned()),
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: rewayah.map(str::to_owned),
        surah: Some(surah),
        ayah: None,
        duration_ms: Some(90_000),
    }
}

fn create_bundled_timestamps_db(path: &Path) {
    let conn = Connection::open(path).expect("create bundled timestamps.db");
    conn.execute_batch(
        "CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL,
            audio_source TEXT NOT NULL,
            version INTEGER NOT NULL,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL
        );
        CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
        );
        INSERT INTO timestamp_meta VALUES ('bundled-1', 'bundled-hafs', 'bundled', 'mp3quran', 2, 11, 0, NULL, '3');
        INSERT INTO ayah_timestamps VALUES
            ('bundled-1', 113, 1, 1000, 4000, 3000),
            ('bundled-1', 113, 2, 4000, 7000, 3000),
            ('bundled-1', 113, 3, 7000, 10000, 3000),
            ('bundled-1', 113, 4, 10000, 13000, 3000),
            ('bundled-1', 113, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 1, 1000, 4000, 3000),
            ('bundled-1', 114, 2, 4000, 7000, 3000),
            ('bundled-1', 114, 3, 7000, 10000, 3000),
            ('bundled-1', 114, 4, 10000, 13000, 3000),
            ('bundled-1', 114, 5, 13000, 16000, 3000),
            ('bundled-1', 114, 6, 16000, 19000, 3000);",
    )
    .expect("seed bundled timestamps.db");
}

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

    // 4. `mushaf_player_previous_verse` crosses back 113:1 -> 112:4 via `timestamps_v5.db` with ZERO CDN!
    let t_prev = engine
        .mushaf_player_previous_verse()
        .expect("prev 113:1->112:4");
    assert_eq!(t_prev.mushaf_state.current_surah, 112);
    assert_eq!(t_prev.mushaf_state.current_ayah, 4);
    assert!(t_prev.mushaf_state.has_timestamps);
    assert!(!t_prev.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 5. `mushaf_player_on_surah_ended` crosses 112 -> 113 -> 114 completely offline with ZERO CDN!
    let t_end_112 = engine
        .mushaf_player_on_surah_ended()
        .expect("surah ended 112->113");
    assert_eq!(t_end_112.mushaf_state.current_surah, 113);
    assert!(!t_end_112.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));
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
fn ffi_503_handover_queue_shuffle_repeat_sleep_carplay_and_multithreaded_mic_stress() {
    let engine = BayaanEngine::in_memory().expect("in_memory engine");

    // 1. Verify exact speed & sleep timer presets via FFI
    let speeds = engine.audio_playback_speed_presets();
    assert_eq!(speeds.options, vec![0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]);
    assert_eq!(speeds.carplay_cycle_rates, vec![0.75, 1.0, 1.25, 1.5]);
    let sleep_presets = engine.audio_sleep_timer_presets();
    assert_eq!(sleep_presets.preset_minutes, vec![5, 15, 30, 45, 60]);
    assert!(sleep_presets.supports_end_of_surah);

    // 2. Main queue operations + Fisher-Yates shuffle + CarPlay ayah label
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![
                make_track("t1", "Al-Fatihah", 1, Some("hafs")),
                make_track("t2", "Al-Baqarah", 2, Some("warsh")),
            ],
            0,
            true,
        )
        .expect("load main");
    let _ = engine
        .audio_queue_play_next(
            AudioSourceKind::Main,
            make_track("t3", "Al-Ikhlas", 112, Some("hafs")),
        )
        .expect("play next");
    let _ = engine
        .audio_queue_add(
            AudioSourceKind::Main,
            vec![make_track("t4", "An-Nas", 114, Some("hafs"))],
        )
        .expect("add queue");
    let snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("queue snapshot");
    assert_eq!(snap.tracks.len(), 4);
    assert_eq!(snap.tracks[1].id, "t3");

    let _ = engine
        .audio_queue_shuffle(AudioSourceKind::Main, 99)
        .expect("shuffle");
    let shuf_snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("shuffled snapshot");
    assert!(shuf_snap.shuffled);
    assert_eq!(shuf_snap.current_index, 0);
    assert_eq!(shuf_snap.tracks[0].id, "t1");

    let _ = engine
        .audio_queue_unshuffle(AudioSourceKind::Main)
        .expect("unshuffle");
    let _ = engine.audio_cycle_repeat_mode().expect("cycle repeat");
    let rep_snap = engine
        .audio_queue_snapshot(AudioSourceKind::Main)
        .expect("repeat snapshot");
    assert_eq!(rep_snap.repeat_mode, RepeatMode::All);

    // CarPlay ayah label formats artist metadata while car_mode is active
    let _ = engine.audio_set_car_mode(true).expect("car mode on");
    let t_car = engine
        .audio_set_car_ayah_label(Some("1:3".to_owned()))
        .expect("car label");
    assert!(t_car.car_mode);
    assert!(
        t_car
            .lock_screen
            .as_ref()
            .is_some_and(|m| m.artist.contains("1:3"))
    );
    let _ = engine.audio_set_car_mode(false).expect("car mode off");

    // 3. Sleep Timer UI option highlighting (`EndOfSurah` and `Minutes(30)`)
    let _ = engine
        .audio_set_sleep_timer(Some(FfiSleepTimerMode::EndOfSurah))
        .expect("sleep eos");
    assert_eq!(
        engine
            .audio_selected_sleep_timer_option()
            .expect("selected eos")
            .as_deref(),
        Some("endOfSurah")
    );
    let _ = engine
        .audio_set_sleep_timer(Some(FfiSleepTimerMode::Minutes { minutes: 30 }))
        .expect("sleep 30m");
    assert_eq!(
        engine
            .audio_selected_sleep_timer_option()
            .expect("selected 30")
            .as_deref(),
        Some("30")
    );
    let _ = engine.audio_set_sleep_timer(None).expect("cancel sleep");

    // 4. #503 Handover: Adhkar -> Mushaf (zero Main flash!) -> Mushaf load failure restores Adhkar paused!
    let t_adhkar = engine
        .audio_unified_start_adhkar_session(
            "morning".to_owned(),
            "Morning Adhkar".to_owned(),
            vec![
                FfiAdhkarItemSpec {
                    track: AudioTrack {
                        id: "d1".to_owned(),
                        source: AudioSourceKind::Adhkar,
                        title: "Dhikr 1".to_owned(),
                        subtitle: "Morning".to_owned(),
                        artist: "Hisnul Muslim".to_owned(),
                        url: "https://cdn.thebayaan.com/adhkar/1.mp3".to_owned(),
                        local_path: None,
                        artwork_url: None,
                        reciter_id: None,
                        rewayah_id: None,
                        surah: None,
                        ayah: None,
                        duration_ms: Some(10_000),
                    },
                    repeat_count: 1,
                },
                FfiAdhkarItemSpec {
                    track: AudioTrack {
                        id: "d2".to_owned(),
                        source: AudioSourceKind::Adhkar,
                        title: "Dhikr 2".to_owned(),
                        subtitle: "Morning".to_owned(),
                        artist: "Hisnul Muslim".to_owned(),
                        url: "https://cdn.thebayaan.com/adhkar/2.mp3".to_owned(),
                        local_path: None,
                        artwork_url: None,
                        reciter_id: None,
                        rewayah_id: None,
                        surah: None,
                        ayah: None,
                        duration_ms: Some(10_000),
                    },
                    repeat_count: 1,
                },
            ],
            0,
            true,
        )
        .expect("start adhkar");
    assert_eq!(t_adhkar.active_channel, FfiAudioChannel::Adhkar);
    assert_eq!(
        t_adhkar.adhkar_track_controls.map(|c| (c.previous, c.next)),
        Some((false, true))
    );

    let t_mushaf = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-1".to_owned(),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.thebayaan.com/audio/hafs-1".to_owned(),
            surah: 112,
            start_ayah: 1,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("alafasy".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf from adhkar");
    assert_eq!(t_mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert!(!t_mushaf.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::UpdateLockScreen { metadata, .. }
        } if metadata.title == "Al-Fatihah"
    )));

    // Mushaf load failure restores Adhkar paused cleanly and emits PlaybackFailure notice!
    let t_failed = engine
        .mushaf_player_on_load_failed("offline".to_owned())
        .expect("mushaf load failed");
    assert_eq!(t_failed.active_channel, FfiAudioChannel::Adhkar);
    assert_eq!(t_failed.playback_state.status, PlaybackStatus::Paused);
    assert!(
        t_failed
            .notices
            .iter()
            .any(|n| n.kind == FfiAudioNoticeKind::PlaybackFailure)
    );

    // Track rewayah resolution & saved-rewayah fallback notice
    let resolved = engine.audio_resolve_track_rewayah(Some("Al-Kisa'i".to_owned()), None, true);
    assert_eq!(resolved.rewayah, RewayahId::Hafs);
    assert!(resolved.is_fallback);
    let t_fb = engine
        .audio_report_saved_rewayah_fallback(RewayahId::Qalun)
        .expect("saved fallback notice");
    assert!(
        t_fb.notices
            .iter()
            .any(|n| n.kind == FfiAudioNoticeKind::SavedRewayahFallback
                && n.rewayah == Some(RewayahId::Qalun))
    );

    // 5. Multi-threaded `set_mic_active` exclusion stress test (zero deadlocks, strict invariants!)
    let mut handles = Vec::new();
    for worker in 0..4u32 {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            for i in 0..20u32 {
                match (worker + i) % 4 {
                    0 => {
                        let t = eng.set_mic_active(true).expect("mic on");
                        assert!(t.mic_active);
                        assert_eq!(t.active_channel, FfiAudioChannel::MicActive);
                        assert_eq!(t.session_mode, FfiAudioSessionMode::MicCapture);
                        assert!(t.ambient_mixer.tracks.iter().all(|a| !a.playing));
                    }
                    1 => {
                        let _ = eng.set_mic_active(false).expect("mic off");
                    }
                    2 => {
                        let _ = eng
                            .audio_set_ambient(FfiAmbientSoundId::Rain, 0.5, i % 2 == 0)
                            .expect("ambient");
                    }
                    _ => {
                        let _ = eng
                            .audio_unified_dispatch(PlayerCommand::TogglePlayPause)
                            .expect("dispatch");
                    }
                }
            }
        }));
    }
    for h in handles {
        h.join().expect("stress thread completed cleanly");
    }
    let final_snap = engine.audio_unified_snapshot().expect("final snapshot");
    if final_snap.mic_active {
        assert_eq!(final_snap.active_channel, FfiAudioChannel::MicActive);
        assert!(final_snap.ambient_mixer.tracks.iter().all(|a| !a.playing));
    }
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

#[test]
fn ffi_repair_r2_repeat_studio_partial_vote_mic_noop_cache_invalidation_and_range_start() {
    use std::sync::atomic::AtomicUsize;

    struct CountingObserver {
        audio_events: Arc<AtomicUsize>,
    }
    impl BayaanEngineObserver for CountingObserver {
        fn on_engine_event(&self, event: FfiEngineEvent) {
            if matches!(event, FfiEngineEvent::AudioTransition { .. }) {
                self.audio_events.fetch_add(1, Ordering::SeqCst);
            }
        }
    }

    let dir = TempDir::new("repair_r2_regressions");
    let user_db_path = dir.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");

    let audio_events = Arc::new(AtomicUsize::new(0));
    engine
        .set_observer(Box::new(CountingObserver {
            audio_events: Arc::clone(&audio_events),
        }))
        .expect("set observer");

    // 1. MINOR-4: set_mic_active suppresses observer AudioTransition on no-op calls
    //    AND exiting mic keeps ambient tracks silent (`any_playing == false`, `enabled == true`).
    let t_noop_false = engine.set_mic_active(false).expect("noop mic off");
    assert!(!t_noop_false.mic_active);
    assert_eq!(
        audio_events.load(Ordering::SeqCst),
        0,
        "no-op set_mic_active(false) must emit 0 AudioTransition events"
    );

    let _ = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("enable rain");
    let before_mic_on = audio_events.load(Ordering::SeqCst);
    let t_mic_on = engine.set_mic_active(true).expect("mic on");
    assert!(t_mic_on.mic_active);
    assert_eq!(audio_events.load(Ordering::SeqCst), before_mic_on + 1);
    let t_noop_true = engine.set_mic_active(true).expect("noop mic on");
    assert_eq!(t_noop_true.transition_seq, t_mic_on.transition_seq);
    assert_eq!(
        audio_events.load(Ordering::SeqCst),
        before_mic_on + 1,
        "repeated set_mic_active(true) must emit 0 extra AudioTransition events"
    );
    let t_mic_off = engine.set_mic_active(false).expect("mic off");
    assert!(!t_mic_off.mic_active);
    assert_eq!(audio_events.load(Ordering::SeqCst), before_mic_on + 2);
    assert!(
        t_mic_off.ambient_mixer.tracks.iter().all(|t| !t.playing),
        "exiting mic must keep all ambient tracks paused (never auto-resume over silence)"
    );
    assert!(
        t_mic_off
            .ambient_mixer
            .tracks
            .iter()
            .any(|t| t.sound_id == FfiAmbientSoundId::Rain && t.enabled),
        "user ambient enabled preference remains preserved"
    );

    // 2. MAJOR-3: Rust-owned Main/Queue Repeat Studio on non-Hafs split verse (Bazzi 112:3 -> entries 3..=4)
    //    with 2,000 ms seek-settle guard and exact 0=infinite / N=N total passes semantics.
    let _ = engine
        .timestamps_cache_surah_json(
            "296".to_owned(),
            112,
            read_fixture_json("bazzi-296", 112),
            "r2".to_owned(),
        )
        .expect("cache bazzi 112");
    let raw_bazzi = engine
        .timestamps_raw_for_surah("296".to_owned(), 112)
        .expect("raw bazzi 112");
    assert_eq!(raw_bazzi.len(), 5);
    let e3 = raw_bazzi[2]; // entry 3
    let e4 = raw_bazzi[3]; // entry 4

    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track("bazzi-112", "Al-Ikhlas", 112, Some("296"))],
            0,
            true,
        )
        .expect("load main bazzi 112");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, e4.timestamp_to_ms + 5_000)
        .expect("track ready");

    let t_start_studio = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 112,
            from_ayah: 3,
            to_ayah: 3,
            verse_repeat_count: 2,
            range_repeat_count: 1,
            rewayat_id: Some("296".to_owned()),
            reciter_rewayah_name: Some("Albizi A'n Ibn Katheer".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start repeat studio");
    assert_eq!(
        t_start_studio.playback_state.repeat_mode,
        RepeatMode::AyahRange
    );
    assert!(t_start_studio.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms,
            }
        } if *position_ms == e3.timestamp_from_ms
    )));

    // Seek lands on entry 3 -> end of entry 3 MUST NOT loop (Bazzi 112:3 spans entries 3..=4!)
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_from_ms + 100,
            Some(10_100),
            true,
        )
        .expect("land e3");
    let t_e3_end = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_to_ms.saturating_sub(50),
            Some(11_000),
            true,
        )
        .expect("e3 end");
    assert!(
        t_e3_end.effects.is_empty(),
        "split Hafs 112:3 must not loop at end of Bazzi entry 3 before entry 4 completes"
    );

    // Advance into entry 4 -> end of entry 4 loops back to entry 3 (verse pass 1 -> 2)!
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_from_ms + 100,
            Some(12_000),
            true,
        )
        .expect("enter e4");
    let t_e4_loop = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(50),
            Some(13_500),
            true,
        )
        .expect("e4 end pass 1");
    assert!(t_e4_loop.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms,
            }
        } if *position_ms == e3.timestamp_from_ms
    )));
    assert_eq!(
        engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .verse_play_count,
        2
    );

    // Stale pre-seek tick 1,200ms later (< 2,000ms settle window) MUST NOT burn pass 2!
    let t_stale = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(20),
            Some(14_700),
            true,
        )
        .expect("stale pre-seek");
    assert!(t_stale.effects.is_empty());
    assert!(engine.audio_repeat_studio_snapshot().expect("snap").active);

    // Seek lands on entry 3, plays through entry 4 -> final pass completes & pauses Main!
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e3.timestamp_from_ms + 80,
            Some(14_900),
            true,
        )
        .expect("land pass 2");
    let _ = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_from_ms + 80,
            Some(16_000),
            true,
        )
        .expect("enter e4 pass 2");
    let t_done = engine
        .audio_repeat_studio_tick(
            AudioSourceKind::Main,
            e4.timestamp_to_ms.saturating_sub(50),
            Some(17_500),
            true,
        )
        .expect("complete pass 2");
    assert_eq!(t_done.playback_state.status, PlaybackStatus::Paused);
    assert_eq!(t_done.playback_state.repeat_mode, RepeatMode::Off);
    assert!(!engine.audio_repeat_studio_snapshot().expect("snap").active);

    // 3. MAJOR-4 + MINOR-5: Partial reciter catalog `has_surah` + 20 Hz resolved-rewayah cache invalidation!
    let partial_catalog_json = r#"[
      {
        "id": "partial-warsh-reciter",
        "name": "Partial Warsh Qari",
        "rewayat": [
          {
            "id": "777",
            "reciter_id": "partial-warsh-reciter",
            "name": "Warsh A'n Nafi'",
            "style": "murattal",
            "server": "https://cdn.example/777",
            "surah_total": 10,
            "surah_list": [1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            "has_timestamps": true
          }
        ]
      }
    ]"#;
    let _ = engine
        .timestamps_cache_surah_json(
            "777".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache 777 s1");
    // Before loading reciters catalog: timing_track_position_cached with None caches unknown rewayah at epoch 1.
    let pre_catalog = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_000, None, RewayahId::Hafs)
        .expect("pre-catalog track");
    assert_eq!(pre_catalog.mode, FfiTimingNumberingMode::Hafs);

    // Hot-load partial reciter catalog -> bumps `reciters_epoch`, invalidating cached `None` rewayah!
    let loaded = engine
        .load_reciters_json(partial_catalog_json.to_owned())
        .expect("load partial catalog");
    assert_eq!(loaded, 1);

    // Partial reciter missing 106/107/99/101/96 selects next smallest discriminating surahs inside 1..=10!
    let missing = engine.timing_missing_sample_surahs("777".to_owned(), None);
    assert!(!missing.is_empty());
    assert!(
        missing.iter().all(|s| (1..=10).contains(s)),
        "partial reciter missing sample surahs {missing:?} must be within catalog surah_list 1..=10"
    );
    assert!(!missing.contains(&106) && !missing.contains(&107));
    assert_eq!(
        engine.timing_discriminating_sample_surahs_for_rewayat("777".to_owned(), RewayahId::Warsh),
        missing
    );

    // 20 Hz steady-state tick now sees Warsh via updated catalog (and hits single-lock cache on repeat ticks)!
    let post_catalog = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_000, None, RewayahId::Hafs)
        .expect("post-catalog track");
    assert_eq!(
        post_catalog.mode,
        FfiTimingNumberingMode::Disabled,
        "after catalog identifies rewayat 777 as Warsh without set vote, ambiguous Fatiha must not coerce to Hafs"
    );
    let post_catalog_cached = engine
        .timing_track_position_cached("777".to_owned(), 1, 2_050, None, RewayahId::Hafs)
        .expect("steady-state 20Hz cached hit");
    assert_eq!(post_catalog_cached.mode, FfiTimingNumberingMode::Disabled);

    // 4. MINOR-6 via FFI: mushaf_player_previous_verse clamps at active range_start!
    let _ = engine
        .timestamps_cache_surah_json(
            "hafs-r2".to_owned(),
            2,
            make_surah_json(2, 5),
            "r2".to_owned(),
        )
        .expect("cache hafs-r2 s2");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-r2".to_owned(),
            reciter_name: "Hafs R2".to_owned(),
            server_url: "https://cdn.example/hafs-r2".to_owned(),
            surah: 2,
            start_ayah: 2,
            range_start_surah: Some(2),
            range_start_ayah: Some(2),
            range_end_surah: Some(2),
            range_end_ayah: Some(4),
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("reciter-hafs-r2".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf r2");
    let t_prev = engine
        .mushaf_player_previous_verse()
        .expect("previous verse at range_start");
    assert_eq!(t_prev.mushaf_state.current_surah, 2);
    assert_eq!(
        t_prev.mushaf_state.current_ayah, 2,
        "previous_verse at range_start 2:2 must clamp to 2:2 instead of stepping to 2:1"
    );
}

#[test]
fn ffi_m4_r4_major1_timeout_bg_vote_major2_short_ayah_major3_eof_pause_major4_deferred_seek() {
    let dir = TempDir::new("m4_r4_regressions");
    let user_db_path = dir.path().join("bayaan_user.db");
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine");

    // 1. MAJOR-1: Post-timeout background set-level vote MUST upgrade immediately from Unknown
    //    to Riwayah once discriminating sample surahs finish caching in `timestamps_v5.db`,
    //    while preserving 5-min retry cooldown throttling for repeated failures!
    let _ = engine
        .timestamps_cache_surah_json(
            "14".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache warsh-14 fatiha");

    let timed_out_verdict = engine
        .timing_complete_set_vote("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()), true)
        .expect("timeout vote");
    assert_eq!(timed_out_verdict, FfiTimingSetClass::Unknown);
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        Some(FfiTimingSetClass::Unknown)
    );
    assert!(
        engine
            .timing_missing_sample_surahs("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()))
            .is_empty(),
        "active retry cooldown must suppress duplicate sample fetches right after timeout"
    );

    // Background downloads finish populating the 5 discriminating Warsh sample surahs:
    for sample_surah in [96u16, 99, 101, 106, 107] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14".to_owned(),
                sample_surah,
                read_fixture_json("warsh-14", sample_surah),
                "r2".to_owned(),
            )
            .expect("cache warsh-14 sample");
    }
    let upgraded_verdict = engine
        .timing_complete_set_vote("14".to_owned(), Some("Warsh A'n Nafi'".to_owned()), false)
        .expect("background vote complete");
    assert_eq!(
        upgraded_verdict,
        FfiTimingSetClass::Riwayah,
        "background vote completion after timeout must immediately upgrade to Riwayah"
    );
    assert_eq!(
        engine.timing_known_set_class("14".to_owned(), Some("Warsh A'n Nafi'".to_owned())),
        Some(FfiTimingSetClass::Riwayah)
    );
    let fatiha_mapping = engine
        .timing_resolve_local_surah_numbering(
            "14".to_owned(),
            1,
            Some("Warsh A'n Nafi'".to_owned()),
            RewayahId::Warsh,
        )
        .expect("resolve fatiha")
        .expect("fatiha present");
    assert_eq!(fatiha_mapping.mode, FfiTimingNumberingMode::Riwayah);

    // Control: repeated failure (< 3 samples cached) keeps cooldown active!
    let _ = engine
        .timing_complete_set_vote(
            "warsh-offline".to_owned(),
            Some("Warsh A'n Nafi'".to_owned()),
            true,
        )
        .expect("offline timeout");
    let still_unknown = engine
        .timing_complete_set_vote(
            "warsh-offline".to_owned(),
            Some("Warsh A'n Nafi'".to_owned()),
            false,
        )
        .expect("offline bg fail");
    assert_eq!(still_unknown, FfiTimingSetClass::Unknown);
    assert!(
        engine
            .timing_missing_sample_surahs(
                "warsh-offline".to_owned(),
                Some("Warsh A'n Nafi'".to_owned())
            )
            .is_empty(),
        "failed background vote must preserve 5-min retry cooldown throttling"
    );

    // 2. MAJOR-2 via FFI: Short ayah 20:1 (541ms: 140..681) executes all 3 repeats cleanly!
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track("taha-20", "Ta-Ha", 20, Some("hafs-taha"))],
            0,
            true,
        )
        .expect("load surah 20");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, 120_000)
        .expect("ready surah 20");
    let raw_20 = vec![
        FfiRawAyahTiming {
            surah: 20,
            ayah: 1,
            timestamp_from_ms: 140,
            timestamp_to_ms: 681,
            duration_ms: 541,
        },
        FfiRawAyahTiming {
            surah: 20,
            ayah: 2,
            timestamp_from_ms: 681,
            timestamp_to_ms: 4_500,
            duration_ms: 3_819,
        },
    ];
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 20,
            from_ayah: 1,
            to_ayah: 1,
            verse_repeat_count: 3,
            range_repeat_count: 1,
            rewayat_id: Some("hafs-taha".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: raw_20,
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start 20:1 studio");
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(1_100), true)
        .expect("land pass 1");
    let t_p1 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 561, Some(1_510), true)
        .expect("end pass 1");
    assert!(t_p1.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                position_ms: 140,
                ..
            }
        }
    )));
    // Stale pre-seek ticks (590, 620, 660 ms) must NOT prematurely terminate 3x repeat!
    for (i, stale) in [590u64, 620, 660].into_iter().enumerate() {
        let t_stale = engine
            .audio_repeat_studio_tick(
                AudioSourceKind::Main,
                stale,
                Some(1_560 + (i as u64) * 50),
                true,
            )
            .expect("stale tick");
        assert!(t_stale.effects.is_empty());
        assert_eq!(
            engine
                .audio_repeat_studio_snapshot()
                .expect("snap")
                .verse_play_count,
            2
        );
    }
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(1_800), true)
        .expect("land pass 2");
    let t_p2 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 565, Some(2_215), true)
        .expect("end pass 2");
    assert!(t_p2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                position_ms: 140,
                ..
            }
        }
    )));
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 150, Some(2_300), true)
        .expect("land pass 3");
    let t_p3 = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 565, Some(2_715), true)
        .expect("end pass 3");
    assert_eq!(t_p3.playback_state.status, PlaybackStatus::Paused);
    assert!(!engine.audio_repeat_studio_snapshot().expect("snap").active);

    // 3. MAJOR-4 via FFI: Uncached surah `from_ayah > 1` deferred seek via
    //    `audio_repeat_studio_attach_timings` AND legacy `audio_repeat_studio_set_timings` + tick,
    //    plus MINOR-2 (no unconditional `PauseAllAmbient` on RepeatStudio `CompleteAndPause`)!
    let _ = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("enable ambient");
    let _ = engine
        .audio_unified_load_queue(
            AudioSourceKind::Main,
            vec![make_track(
                "baqara-2",
                "Al-Baqarah",
                2,
                Some("uncached-hafs"),
            )],
            0,
            true,
        )
        .expect("load surah 2");
    let _ = engine
        .audio_unified_on_track_ready(AudioSourceKind::Main, 600_000)
        .expect("ready surah 2");
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 3,
            to_ayah: 4,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            rewayat_id: Some("uncached-hafs".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start uncached surah 2 studio");
    assert!(
        engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .pending_initial_seek
    );
    let raw_s2: Vec<FfiRawAyahTiming> = (1..=5u16)
        .map(|a| FfiRawAyahTiming {
            surah: 2,
            ayah: a,
            timestamp_from_ms: u64::from(a - 1) * 3_000 + 1_000,
            timestamp_to_ms: u64::from(a) * 3_000 + 1_000,
            duration_ms: 3_000,
        })
        .collect();
    let t_attach = engine
        .audio_repeat_studio_attach_timings(
            2,
            Some("uncached-hafs".to_owned()),
            Some("Hafs A'n Assem".to_owned()),
            raw_s2.clone(),
        )
        .expect("attach timings");
    assert!(t_attach.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 7_000,
            }
        }
    )));
    assert!(
        !engine
            .audio_repeat_studio_snapshot()
            .expect("snap")
            .pending_initial_seek
    );
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 7_050, Some(5_100), true)
        .expect("land 2:3");
    let _ = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 10_200, Some(8_200), true)
        .expect("enter 2:4");
    let t_complete = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 12_920, Some(10_920), true)
        .expect("complete 2:3-4");
    assert_eq!(t_complete.playback_state.status, PlaybackStatus::Paused);
    assert!(
        !t_complete
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::PauseAllAmbient)),
        "CompleteAndPause must not unconditionally emit PauseAllAmbient (MINOR-2)"
    );

    // Also verify legacy `audio_repeat_studio_set_timings` + first `tick` triggers deferred seek!
    let _ = engine
        .audio_repeat_studio_start(FfiRepeatStudioRequest {
            source: AudioSourceKind::Main,
            surah: 2,
            from_ayah: 3,
            to_ayah: 4,
            verse_repeat_count: 1,
            range_repeat_count: 1,
            rewayat_id: Some("uncached-hafs".to_owned()),
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            raw_timings: Vec::new(),
            seek_to_start: true,
            // @ai-start
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("restart uncached surah 2 studio");
    let snap_after_set = engine
        .audio_repeat_studio_set_timings(
            2,
            Some("uncached-hafs".to_owned()),
            Some("Hafs A'n Assem".to_owned()),
            raw_s2,
        )
        .expect("legacy set timings");
    assert!(snap_after_set.pending_initial_seek);
    let t_first_tick = engine
        .audio_repeat_studio_tick(AudioSourceKind::Main, 300, Some(12_000), true)
        .expect("first tick deferred seek");
    assert!(t_first_tick.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::Coordinator {
            effect: FfiAudioEffect::SeekToMs {
                source: AudioSourceKind::Main,
                position_ms: 7_000,
            }
        }
    )));

    // 4. MAJOR-1 (Mushaf path) + MAJOR-3 via FFI:
    //    (a) `mushaf_player_complete_timing_vote(..., true)` timeout -> sample surahs arrive ->
    //        `mushaf_player_complete_timing_vote(..., false)` upgrades cleanly!
    let _ = engine
        .timestamps_cache_surah_json(
            "14-mushaf-bg".to_owned(),
            1,
            read_fixture_json("warsh-14", 1),
            "r2".to_owned(),
        )
        .expect("cache warsh mushaf-bg fatiha");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "14-mushaf-bg".to_owned(),
            reciter_name: "Warsh SlowNet".to_owned(),
            server_url: "https://cdn.example/14-bg".to_owned(),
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
            reciter_id: Some("warsh-slow".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf warsh slow");
    let t_mushaf_timeout = engine
        .mushaf_player_complete_timing_vote("14-mushaf-bg".to_owned(), true)
        .expect("mushaf vote timeout");
    assert_eq!(
        t_mushaf_timeout.mushaf_state.numbering_mode,
        FfiTimingNumberingMode::Disabled
    );
    for sample_surah in [96u16, 99, 101, 106, 107] {
        let _ = engine
            .timestamps_cache_surah_json(
                "14-mushaf-bg".to_owned(),
                sample_surah,
                read_fixture_json("warsh-14", sample_surah),
                "r2".to_owned(),
            )
            .expect("cache warsh mushaf-bg sample");
    }
    let _ = engine
        .mushaf_player_complete_timing_vote("14-mushaf-bg".to_owned(), false)
        .expect("mushaf vote bg upgrade");
    assert_eq!(
        engine.timing_known_set_class(
            "14-mushaf-bg".to_owned(),
            Some("Warsh A'n Nafi'".to_owned())
        ),
        Some(FfiTimingSetClass::Riwayah),
        "mushaf_player_complete_timing_vote(false) after timeout must upgrade set class immediately"
    );

    //    (b) Mushaf `on_external_pause` followed by `mushaf_player_on_surah_ended`
    //        resets `paused == false` and keeps Lock Screen `is_playing == true`!
    let _ = engine
        .timestamps_cache_surah_json(
            "hafs-eof-ffi".to_owned(),
            1,
            make_surah_json(1, 7),
            "r2".to_owned(),
        )
        .expect("cache hafs-eof-ffi s1");
    let _ = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-eof-ffi".to_owned(),
            reciter_name: "Alafasy".to_owned(),
            server_url: "https://cdn.example/afs".to_owned(),
            surah: 1,
            start_ayah: 7,
            range_start_surah: Some(1),
            range_start_ayah: Some(5),
            range_end_surah: Some(1),
            range_end_ayah: Some(7),
            verse_repeat: 1,
            range_repeat: 2,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
            mushaf_rewayah: Some(RewayahId::Hafs),
            reciter_id: Some("alafasy".to_owned()),
            // @ai-start
            start_unit: None,
            range_start_unit: None,
            range_end_unit: None,
            // @ai-end
        })
        .expect("start mushaf eof");
    let t_paused = engine
        .audio_unified_on_external_pause(AudioSourceKind::Mushaf)
        .expect("external pause");
    assert!(t_paused.mushaf_state.paused);
    let t_eof = engine
        .mushaf_player_on_surah_ended()
        .expect("surah ended repeat");
    assert!(!t_eof.mushaf_state.paused);
    assert_eq!(t_eof.playback_state.status, PlaybackStatus::Playing);
    assert_eq!(t_eof.lock_screen.as_ref().map(|l| l.is_playing), Some(true));
}
