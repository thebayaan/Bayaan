// @ai-generated
//! Regression tests for timing numbering, the local timings cache and the Mushaf player's use of
//! that cache.

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{LocalTimestampCacheDb, RawAyahTiming, TIMESTAMPS_CACHE_DB_FILENAME};
use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiMushafPlaybackRequest, FfiMushafPlayerEffect,
    FfiRawAyahTiming, FfiRepeatStudioRequest, FfiSurahTimingMapping, FfiTimingNumberingMode,
    FfiTimingSetClass, FfiUnifiedAudioEffect, FfiUnifiedAudioTransition,
};
use bayaan_models::{AudioSourceKind, AudioTrack, RewayahId};

/// Verse 1 starts here in the timings a test stores as stale...
const STALE_START_MS: u64 = 1_000;
/// ...and here in the ones it downloads.
const FRESH_START_MS: u64 = 5_000;
const AYAH_MS: u64 = 2_000;

/// Surahs that decide how a Warsh set is numbered, with their Warsh verse counts.
const WARSH_SAMPLES: [(u16, u16); 5] = [(106, 5), (107, 6), (99, 9), (101, 10), (96, 20)];

/// Downloads that carry no usable verse timing.
const UNUSABLE_DOWNLOADS: [&str; 5] = [
    "[]",
    r#"{"ayahs":[]}"#,
    r#"[{"surahNumber":112,"ayahNumber":1},{"surahNumber":112,"ayahNumber":2}]"#,
    r#"[{"ayah":1,"start_time":0,"end_time":3000},{"ayah":2,"start_time":3000,"end_time":6000}]"#,
    r#"[{"surahNumber":112,"ayahNumber":0,"timestampFrom":0,"timestampTo":4000,"durationMs":4000}]"#,
];

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(prefix: &str) -> Self {
        static SEQ: AtomicU64 = AtomicU64::new(0);
        let id = SEQ.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!(
            "bayaan_timings_{prefix}_{}_{id}",
            std::process::id()
        ));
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

fn open_engine(dir: &TempDir) -> Arc<BayaanEngine> {
    BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(
            dir.path()
                .join("bayaan_user.db")
                .to_string_lossy()
                .into_owned(),
        ),
        ..BayaanEngineConfig::default()
    })
    .expect("open engine")
}

/// Loads a catalogue of one reciter with these `(rewayat id, catalogue name)` sets.
fn load_catalogue(engine: &BayaanEngine, sets: &[(&str, &str)]) {
    let streams: Vec<String> = sets
        .iter()
        .map(|(id, name)| {
            format!(
                r#"{{"id":"{id}","reciter_id":"qari","name":"{name}","style":"murattal","server":"https://cdn.example/{id}","surah_total":114,"has_timestamps":true}}"#
            )
        })
        .collect();
    engine
        .load_reciters_json(format!(
            r#"[{{"id":"qari","name":"Qari","rewayat":[{}]}}]"#,
            streams.join(",")
        ))
        .expect("load catalogue");
}

fn timings(surah: u16, ayahs: u16, start_ms: u64) -> Vec<FfiRawAyahTiming> {
    (1..=ayahs)
        .map(|ayah| {
            let from = start_ms + u64::from(ayah - 1) * AYAH_MS;
            FfiRawAyahTiming {
                surah,
                ayah,
                timestamp_from_ms: from,
                timestamp_to_ms: from + AYAH_MS,
                duration_ms: AYAH_MS,
            }
        })
        .collect()
}

/// The JSON the CDN serves for these timings.
fn cdn_json(rows: &[FfiRawAyahTiming]) -> String {
    let rows: Vec<String> = rows
        .iter()
        .map(|r| {
            format!(
                r#"{{"surahNumber":{},"ayahNumber":{},"timestampFrom":{},"timestampTo":{},"durationMs":{}}}"#,
                r.surah, r.ayah, r.timestamp_from_ms, r.timestamp_to_ms, r.duration_ms
            )
        })
        .collect();
    format!("[{}]", rows.join(","))
}

/// Stores the current timings of `surah`, as a download does.
fn store_download(engine: &BayaanEngine, set: &str, surah: u16, ayahs: u16) {
    let stored = engine
        .timestamps_cache_surah_json(
            set.to_owned(),
            surah,
            cdn_json(&timings(surah, ayahs, FRESH_START_MS)),
            "r2".to_owned(),
        )
        .expect("store download");
    assert_eq!(stored, u32::from(ayahs));
}

/// Leaves timings cached by an older app version, which the CDN has regenerated since.
fn store_stale_timings(dir: &TempDir, set: &str, surah: u16, ayahs: u16) {
    let rows: Vec<RawAyahTiming> = timings(surah, ayahs, STALE_START_MS)
        .into_iter()
        .map(|t| RawAyahTiming {
            surah: t.surah,
            ayah: t.ayah,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        })
        .collect();
    LocalTimestampCacheDb::open_read_write(dir.path().join(TIMESTAMPS_CACHE_DB_FILENAME))
        .expect("open timings cache")
        .write_surah_timings(set, surah, &rows, "r2", 1_700_000_000_000, 1)
        .expect("store stale timings");
}

fn resolve_stored(
    engine: &BayaanEngine,
    set: &str,
    surah: u16,
    label: Option<&str>,
) -> FfiSurahTimingMapping {
    engine
        .timing_resolve_local_surah_numbering(
            set.to_owned(),
            surah,
            label.map(str::to_owned),
            RewayahId::Hafs,
        )
        .expect("resolve stored timings")
        .expect("timings are stored")
}

fn resolve_download(
    engine: &BayaanEngine,
    set: &str,
    surah: u16,
    ayahs: u16,
    label: Option<&str>,
) -> FfiSurahTimingMapping {
    engine
        .timing_resolve_surah_numbering(
            set.to_owned(),
            surah,
            cdn_json(&timings(surah, ayahs, FRESH_START_MS)),
            label.map(str::to_owned),
            RewayahId::Hafs,
        )
        .expect("resolve downloaded timings")
}

fn mushaf_request(set: &str, surah: u16, start_ayah: u16) -> FfiMushafPlaybackRequest {
    FfiMushafPlaybackRequest {
        rewayat_id: set.to_owned(),
        reciter_name: "Qari".to_owned(),
        server_url: format!("https://cdn.example/{set}"),
        surah,
        start_ayah,
        range_start_surah: None,
        range_start_ayah: None,
        range_end_surah: None,
        range_end_ayah: None,
        verse_repeat: 1,
        range_repeat: 1,
        rate: 1.0,
        reciter_rewayah_name: Some("Hafs A'n Assem".to_owned()),
        mushaf_rewayah: Some(RewayahId::Hafs),
        reciter_id: Some("qari".to_owned()),
        // @ai-start
        start_unit: None,
        range_start_unit: None,
        range_end_unit: None,
        // @ai-end
    }
}

fn main_track() -> AudioTrack {
    AudioTrack {
        id: "main-1".to_owned(),
        source: AudioSourceKind::Main,
        title: "Al-Fatihah".to_owned(),
        subtitle: "Hafs".to_owned(),
        artist: "Qari".to_owned(),
        url: "https://cdn.example/other-set/001.mp3".to_owned(),
        local_path: None,
        artwork_url: None,
        reciter_id: Some("qari".to_owned()),
        rewayah_id: Some("other-set".to_owned()),
        surah: Some(1),
        ayah: None,
        duration_ms: Some(60_000),
    }
}

fn asks_to_download(transition: &FfiUnifiedAudioTransition, wanted: u16) -> bool {
    transition.effects.iter().any(|e| {
        matches!(
            e,
            FfiUnifiedAudioEffect::MushafPlayer {
                effect: FfiMushafPlayerEffect::FetchTimestamps { surah, .. }
            } if *surah == wanted
        )
    })
}

/// Where the Mushaf player starts the audio, when the transition loads any.
fn audio_starts_at(transition: &FfiUnifiedAudioTransition) -> Option<u64> {
    transition.effects.iter().find_map(|e| match e {
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::LoadSurahAudio { seek_ms, .. },
        } => Some(*seek_ms),
        _ => None,
    })
}

// ── Rewayah of a timing set ─────────────────────────────────────────────────

/// iOS passes the label it shows for the reciter: the registry's display name, or that name in
/// the app language. Every entry point must number the set by its catalogue rewayah regardless.
#[test]
fn a_label_from_the_ui_never_replaces_the_catalogue_rewayah() {
    // Quraysh has 4 verses in the Hafs count and 5 in al-Duri's.
    let open = || {
        let dir = TempDir::new("label");
        let engine = open_engine(&dir);
        load_catalogue(&engine, &[("duri-set", "Aldori A'n Abi Amr")]);
        store_download(&engine, "duri-set", 106, 5);
        (dir, engine)
    };
    for label in [
        None,
        Some("Al-Duri (Abu Amr)"),
        Some("الدوري (أبو عمرو)"),
        Some("Hafs"),
    ] {
        let (_dir, engine) = open();
        let stored = resolve_stored(&engine, "duri-set", 106, label);
        assert_eq!(
            stored.reciter_rewayah_slug.as_deref(),
            Some("al-duri-abi-amr"),
            "label {label:?}"
        );
        assert_eq!(
            stored.mode,
            FfiTimingNumberingMode::Riwayah,
            "label {label:?}"
        );

        let (_dir, engine) = open();
        let downloaded = resolve_download(&engine, "duri-set", 106, 5, label);
        assert_eq!(
            downloaded.mode,
            FfiTimingNumberingMode::Riwayah,
            "label {label:?}"
        );

        let (_dir, engine) = open();
        // Twice: the second position tick reads the numbering the first one cached.
        for _ in 0..2 {
            let tick = engine
                .timing_track_position_cached(
                    "duri-set".to_owned(),
                    106,
                    FRESH_START_MS + 4 * AYAH_MS + 1,
                    label.map(str::to_owned),
                    RewayahId::Hafs,
                )
                .expect("track position");
            assert_eq!(tick.active_ayah.map(|a| a.entry_ayah), Some(5));
        }

        let (_dir, engine) = open();
        engine
            .audio_repeat_studio_start(FfiRepeatStudioRequest {
                source: AudioSourceKind::Main,
                surah: 106,
                from_ayah: 1,
                to_ayah: 4,
                verse_repeat_count: 1,
                range_repeat_count: 2,
                rewayat_id: Some("duri-set".to_owned()),
                reciter_rewayah_name: label.map(str::to_owned),
                mushaf_rewayah: None,
                raw_timings: timings(106, 5, FRESH_START_MS),
                seek_to_start: true,
                // @ai-start
                range_start_unit: None,
                range_end_unit: None,
                // @ai-end
            })
            .expect("start repeat studio");
        assert_eq!(
            engine
                .audio_repeat_studio_snapshot()
                .expect("repeat studio")
                .numbering_mode,
            FfiTimingNumberingMode::Riwayah,
            "label {label:?}"
        );

        let (_dir, engine) = open();
        let missing =
            engine.timing_missing_sample_surahs("duri-set".to_owned(), label.map(str::to_owned));
        assert_eq!(missing, vec![107, 101, 91, 86], "label {label:?}");
        assert_eq!(
            engine
                .timing_get_remembered_rewayah("duri-set".to_owned())
                .as_deref(),
            Some("al-duri-abi-amr"),
            "label {label:?}"
        );
    }
}

/// Al-Fatihah has 7 verses in both counts, so an unknown rewayah used to number it like Hafs.
#[test]
fn an_arabic_label_does_not_number_a_warsh_fatihah_like_hafs() {
    let dir = TempDir::new("fatihah");
    let engine = open_engine(&dir);
    load_catalogue(&engine, &[("warsh-set", "Warsh A'n Nafi'")]);
    store_download(&engine, "warsh-set", 1, 7);
    for (surah, ayahs) in WARSH_SAMPLES {
        store_download(&engine, "warsh-set", surah, ayahs);
    }

    let mapping = resolve_stored(&engine, "warsh-set", 1, Some("ورش"));
    assert_eq!(mapping.mode, FfiTimingNumberingMode::Riwayah);
    // Warsh counts the basmala as no verse: its verse 1 is 1:2 in the Hafs count.
    let entry = engine
        .timing_start_entry_for_hafs_ayah("warsh-set".to_owned(), 1, 2, Some("ورش".to_owned()))
        .expect("start entry")
        .expect("1:2 is recited");
    assert_eq!(entry.ayah, 1);
}

/// `RewayahMemory` numbers a set the catalogue no longer lists. A label that names no known
/// rewayah says nothing about it.
#[test]
fn an_unreadable_label_keeps_the_remembered_rewayah() {
    let dir = TempDir::new("memory");
    {
        let engine = open_engine(&dir);
        engine
            .timing_remember_rewayah("gone-set".to_owned(), "Warsh A'n Nafi'".to_owned())
            .expect("remember");
        store_download(&engine, "gone-set", 106, 5);
        load_catalogue(&engine, &[("other-set", "Hafs A'n Assem")]);

        let mapping = resolve_stored(&engine, "gone-set", 106, Some("ورش"));
        assert_eq!(mapping.reciter_rewayah_slug.as_deref(), Some("warsh"));
        assert_eq!(mapping.mode, FfiTimingNumberingMode::Riwayah);
        engine
            .timing_complete_set_vote("gone-set".to_owned(), Some("ورش".to_owned()), true)
            .expect("vote timed out");
        assert_eq!(
            engine
                .timing_get_remembered_rewayah("gone-set".to_owned())
                .as_deref(),
            Some("warsh")
        );
    }
    assert_eq!(
        open_engine(&dir)
            .timing_get_remembered_rewayah("gone-set".to_owned())
            .as_deref(),
        Some("warsh"),
        "still remembered after a restart"
    );
}

#[test]
fn a_catalogue_update_reaches_callers_that_pass_a_label() {
    let dir = TempDir::new("catalogue_update");
    let engine = open_engine(&dir);
    store_download(&engine, "set", 106, 5);
    load_catalogue(&engine, &[("set", "Warsh A'n Nafi'")]);
    for label in [Some("Warsh"), Some("ورش"), None] {
        assert_eq!(
            resolve_stored(&engine, "set", 106, label)
                .reciter_rewayah_slug
                .as_deref(),
            Some("warsh"),
            "label {label:?}"
        );
    }

    load_catalogue(&engine, &[("set", "Qalon A'n Nafi'")]);
    for label in [Some("Warsh"), Some("قالون"), None] {
        assert_eq!(
            resolve_stored(&engine, "set", 106, label)
                .reciter_rewayah_slug
                .as_deref(),
            Some("qalun"),
            "label {label:?}"
        );
    }
}

/// A set only the caller knows about: its label is all there is, and the last one counts.
#[test]
fn a_readable_label_numbers_a_set_the_catalogue_does_not_list() {
    let dir = TempDir::new("unlisted");
    let engine = open_engine(&dir);
    store_download(&engine, "unlisted-set", 106, 5);
    assert_eq!(
        resolve_stored(&engine, "unlisted-set", 106, None).reciter_rewayah_slug,
        None
    );
    engine
        .timing_complete_set_vote("unlisted-set".to_owned(), Some("Warsh".to_owned()), true)
        .expect("vote timed out");
    for (label, slug) in [
        (None, "warsh"),
        (Some("Qalun"), "qalun"),
        (None, "qalun"),
        (Some("Warsh"), "warsh"),
    ] {
        assert_eq!(
            resolve_stored(&engine, "unlisted-set", 106, label)
                .reciter_rewayah_slug
                .as_deref(),
            Some(slug),
            "label {label:?}"
        );
    }
}

/// iOS starts the Mushaf player with the reciter's display name.
#[test]
fn the_mushaf_player_numbers_a_set_by_its_catalogue_rewayah() {
    for label in [
        None,
        Some("Al-Duri (Abu Amr)"),
        Some("الدوري (أبو عمرو)"),
        Some("not a rewayah"),
    ] {
        let dir = TempDir::new("mushaf_label");
        let engine = open_engine(&dir);
        load_catalogue(&engine, &[("duri-set", "Aldori A'n Abi Amr")]);
        store_download(&engine, "duri-set", 106, 5);
        let start = engine
            .mushaf_player_start(FfiMushafPlaybackRequest {
                reciter_rewayah_name: label.map(str::to_owned),
                verse_repeat: 2, // refused without verse tracking
                ..mushaf_request("duri-set", 106, 1)
            })
            .expect("start");
        assert!(start.mushaf_state.active, "label {label:?}");
        assert_eq!(
            start.mushaf_state.numbering_mode,
            FfiTimingNumberingMode::Riwayah,
            "label {label:?}"
        );
    }
}

/// `BayaanAudioPlayer.resolvedRewayah(for:)` passes the display name too.
#[test]
fn a_display_name_shows_the_mushaf_of_the_reciter() {
    let engine = BayaanEngine::in_memory().expect("engine");
    for (label, shown) in [
        ("Al-Duri (Abu Amr)", RewayahId::Duri),
        ("الدوري (أبو عمرو)", RewayahId::Duri),
        ("ورش", RewayahId::Warsh),
        ("Shu'bah", RewayahId::Shubah),
    ] {
        let resolved = engine.audio_resolve_track_rewayah(Some(label.to_owned()), None, true);
        assert_eq!(resolved.rewayah, shown, "{label}");
        assert!(!resolved.is_fallback, "{label}");
    }
}

/// Every label of the registry names the rewayah it belongs to.
#[test]
fn every_registry_label_resolves() {
    for entry in bayaan_content::CANONICAL_REWAYAT_REGISTRY {
        for label in [entry.display_name, entry.display_name_ar] {
            assert_eq!(
                bayaan_audio::CanonicalRewayah::resolve_from_name(label).map(|r| r.as_slug()),
                entry.canonical_rewayah_id,
                "{label}"
            );
        }
    }
}

// ── Stale timings in the Mushaf player ──────────────────────────────────────

#[test]
fn the_mushaf_player_downloads_regenerated_timings_before_using_stale_ones() {
    let dir = TempDir::new("stale_start");
    store_stale_timings(&dir, "hafs-set", 112, 4);
    let engine = open_engine(&dir);

    let start = engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start");
    assert!(asks_to_download(&start, 112));
    assert_eq!(audio_starts_at(&start), None);

    let provided = engine
        .mushaf_player_provide_timestamps_json(
            "hafs-set".to_owned(),
            112,
            cdn_json(&timings(112, 4, FRESH_START_MS)),
        )
        .expect("provide download");
    assert_eq!(
        audio_starts_at(&provided),
        Some(FRESH_START_MS + 2 * AYAH_MS)
    );

    // The download was stored, so the next start needs no network.
    let again = engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start again");
    assert!(!asks_to_download(&again, 112));
    assert_eq!(audio_starts_at(&again), Some(FRESH_START_MS + 2 * AYAH_MS));
}

#[test]
fn the_mushaf_player_downloads_regenerated_timings_when_it_reaches_the_next_surah() {
    let dir = TempDir::new("stale_next");
    store_stale_timings(&dir, "hafs-set", 113, 5);
    let engine = open_engine(&dir);
    store_download(&engine, "hafs-set", 112, 4);

    let start = engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 4))
        .expect("start");
    assert!(!asks_to_download(&start, 112));
    let ended = engine.mushaf_player_on_surah_ended().expect("surah ended");
    assert_eq!(ended.mushaf_state.current_surah, 113);
    assert!(asks_to_download(&ended, 113));
    assert_eq!(audio_starts_at(&ended), None);
}

/// Offline, the stale timings are all there is. They stay marked stale, so that the next start
/// tries the download again.
#[test]
fn the_mushaf_player_falls_back_to_stale_timings_when_the_download_fails() {
    let dir = TempDir::new("stale_fallback");
    store_stale_timings(&dir, "hafs-set", 112, 4);
    let engine = open_engine(&dir);
    engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start");

    let fallback = engine
        .mushaf_player_provide_cached_timestamps("hafs-set".to_owned(), 112)
        .expect("fall back")
        .expect("stale timings are stored");
    assert!(fallback.mushaf_state.has_timestamps);
    assert_eq!(
        audio_starts_at(&fallback),
        Some(STALE_START_MS + 2 * AYAH_MS)
    );

    let status = engine.timestamps_local_surah_status("hafs-set".to_owned(), 112);
    assert!(!status.is_fresh);
    assert_eq!(status.data_version, 1);
    let again = engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start again");
    assert!(asks_to_download(&again, 112));
}

#[test]
fn stored_timings_only_start_the_session_that_waits_for_them() {
    let dir = TempDir::new("fallback_guard");
    store_stale_timings(&dir, "hafs-set", 112, 4);
    store_stale_timings(&dir, "hafs-set", 113, 5);
    let engine = open_engine(&dir);
    let ignored = |set: &str, surah: u16| {
        let before = engine.audio_unified_snapshot().expect("snapshot");
        let provided = engine
            .mushaf_player_provide_cached_timestamps(set.to_owned(), surah)
            .expect("provide");
        let after = engine.audio_unified_snapshot().expect("snapshot");
        provided.is_none() && before.transition_seq == after.transition_seq
    };
    assert!(ignored("hafs-set", 112), "nothing is playing");

    engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 1))
        .expect("start");
    assert!(ignored("hafs-set", 113), "another surah");
    assert!(ignored("other-set", 112), "another reciter");
    engine
        .mushaf_player_provide_cached_timestamps("hafs-set".to_owned(), 112)
        .expect("fall back")
        .expect("stale timings are stored");
    // A failure after this point is the audio's, and must not restart the surah.
    assert!(ignored("hafs-set", 112), "already playing");

    engine
        .mushaf_player_start(mushaf_request("hafs-set", 114, 1))
        .expect("start a surah that is not stored");
    assert!(ignored("hafs-set", 114), "nothing stored");

    engine
        .mushaf_player_start(mushaf_request("hafs-set", 113, 1))
        .expect("start");
    engine
        .audio_unified_load_queue(AudioSourceKind::Main, vec![main_track()], 0, true)
        .expect("play in the main player");
    assert!(ignored("hafs-set", 113), "the main player took over");
}

/// Both hosts report a failed timings download with `mushaf_player_on_load_failed`.
#[test]
fn a_failed_timings_download_plays_the_stale_timings() {
    let dir = TempDir::new("load_failed");
    store_stale_timings(&dir, "hafs-set", 112, 4);
    let engine = open_engine(&dir);
    engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start");
    let fallback = engine
        .mushaf_player_on_load_failed("offline".to_owned())
        .expect("timings failed");
    assert_eq!(
        audio_starts_at(&fallback),
        Some(STALE_START_MS + 2 * AYAH_MS)
    );
    assert!(fallback.notices.is_empty());

    let failed = engine
        .mushaf_player_on_load_failed("no audio".to_owned())
        .expect("audio failed");
    assert!(!failed.mushaf_state.active);
}

#[test]
fn a_failed_timings_download_without_stored_timings_ends_playback() {
    let dir = TempDir::new("load_failed_nothing");
    let engine = open_engine(&dir);
    engine
        .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
        .expect("start");
    let failed = engine
        .mushaf_player_on_load_failed("offline".to_owned())
        .expect("timings failed");
    assert!(!failed.mushaf_state.active);
    // The reader shows the exact reason itself.
    assert!(failed.notices.is_empty());
}

/// Follow-along still reads stale timings while it upgrades them.
#[test]
fn stale_timings_stay_readable() {
    let dir = TempDir::new("stale_read");
    store_stale_timings(&dir, "hafs-set", 112, 4);
    let engine = open_engine(&dir);
    assert_eq!(
        engine
            .timestamps_raw_for_surah("hafs-set".to_owned(), 112)
            .expect("raw timings"),
        timings(112, 4, STALE_START_MS)
    );
    let verses = engine
        .timestamps_for_surah("hafs-set".to_owned(), 112)
        .expect("verse timings");
    let starts: Vec<u64> = verses.iter().map(|v| v.timestamp_from_ms).collect();
    assert_eq!(starts, vec![1_000, 3_000, 5_000, 7_000]);
}

// ── Unusable downloads ──────────────────────────────────────────────────────

#[test]
fn an_unusable_download_never_replaces_stored_timings() {
    for payload in UNUSABLE_DOWNLOADS {
        let dir = TempDir::new("unusable");
        store_stale_timings(&dir, "hafs-set", 112, 4);
        let engine = open_engine(&dir);
        let stored = |surah: u16| {
            engine.timestamps_cache_surah_json(
                "hafs-set".to_owned(),
                surah,
                payload.to_owned(),
                "r2".to_owned(),
            )
        };

        assert!(stored(112).is_err(), "{payload}");
        let status = engine.timestamps_local_surah_status("hafs-set".to_owned(), 112);
        assert!(status.is_cached, "{payload}");
        assert!(!status.is_fresh, "still to be upgraded: {payload}");
        assert_eq!(
            engine
                .timestamps_raw_for_surah("hafs-set".to_owned(), 112)
                .expect("raw timings"),
            timings(112, 4, STALE_START_MS),
            "{payload}"
        );

        // A surah that was never stored stays missing, so it is asked for again.
        assert!(stored(113).is_err(), "{payload}");
        assert!(
            !engine.timestamps_is_surah_cached_locally("hafs-set".to_owned(), 113),
            "{payload}"
        );
    }
}

#[test]
fn the_mushaf_player_refuses_an_unusable_download() {
    for payload in UNUSABLE_DOWNLOADS {
        let dir = TempDir::new("mushaf_unusable");
        store_stale_timings(&dir, "hafs-set", 112, 4);
        let engine = open_engine(&dir);
        engine
            .mushaf_player_start(mushaf_request("hafs-set", 112, 3))
            .expect("start");
        assert!(
            engine
                .mushaf_player_provide_timestamps_json(
                    "hafs-set".to_owned(),
                    112,
                    payload.to_owned()
                )
                .is_err(),
            "{payload}"
        );
        assert!(
            !engine
                .timestamps_local_surah_status("hafs-set".to_owned(), 112)
                .is_fresh,
            "{payload}"
        );
    }
}

/// iOS resolves the numbering of whatever it downloaded, stored or not.
#[test]
fn an_unusable_download_never_switches_follow_along_off() {
    for payload in UNUSABLE_DOWNLOADS {
        let dir = TempDir::new("unusable_numbering");
        let engine = open_engine(&dir);
        store_download(&engine, "hafs-set", 112, 4);
        let active_ayah = || {
            engine
                .timing_track_position_cached(
                    "hafs-set".to_owned(),
                    112,
                    FRESH_START_MS + 1,
                    None,
                    RewayahId::Hafs,
                )
                .expect("track position")
                .active_ayah
                .map(|a| a.entry_ayah)
        };
        assert_eq!(active_ayah(), Some(1), "{payload}");
        assert!(
            engine
                .timing_resolve_surah_numbering(
                    "hafs-set".to_owned(),
                    112,
                    payload.to_owned(),
                    None,
                    RewayahId::Hafs,
                )
                .is_err(),
            "{payload}"
        );
        assert_eq!(active_ayah(), Some(1), "{payload}");
        assert!(
            engine
                .parse_cdn_timestamps_json(112, payload.to_owned())
                .is_err(),
            "{payload}"
        );
    }
}

/// A download may open with the basmala, as ayah 0, and list the verses in any order.
#[test]
fn a_usable_download_keeps_its_verses() {
    let dir = TempDir::new("usable");
    let engine = open_engine(&dir);
    let json = r#"{"ayahs":[
        {"ayah_number":2,"timestamp_from":6000,"timestamp_to":9000},
        {"ayah_number":0,"timestamp_from":0,"timestamp_to":4000},
        {"ayah_number":1,"timestamp_from":4000,"timestamp_to":6000}
    ]}"#;
    let verses = engine
        .parse_cdn_timestamps_json(108, json.to_owned())
        .expect("parse");
    let parsed: Vec<(u16, u64, u64, u64)> = verses
        .iter()
        .map(|v| {
            (
                v.verse_key.ayah,
                v.timestamp_from_ms,
                v.timestamp_to_ms,
                v.duration_ms,
            )
        })
        .collect();
    assert_eq!(
        parsed,
        vec![(1, 4_000, 6_000, 2_000), (2, 6_000, 9_000, 3_000)]
    );

    assert_eq!(
        engine
            .timestamps_cache_surah_json("hafs-set".to_owned(), 108, json.to_owned(), String::new())
            .expect("store"),
        3
    );
    let stored: Vec<(u16, u16)> = engine
        .timestamps_raw_for_surah("hafs-set".to_owned(), 108)
        .expect("raw timings")
        .iter()
        .map(|r| (r.surah, r.ayah))
        .collect();
    assert_eq!(stored, vec![(108, 0), (108, 1), (108, 2)]);
}

// ── The set-level numbering vote ────────────────────────────────────────────

/// Android answers `needs_set_class` by voting again, and a failed vote starts the five-minute
/// cooldown afresh. Reported during the cooldown, it kept the cooldown from ever ending.
#[test]
fn a_failed_vote_in_its_cooldown_is_not_reported_as_outstanding() {
    let dir = TempDir::new("cooldown");
    let engine = open_engine(&dir);
    load_catalogue(&engine, &[("warsh-set", "Warsh A'n Nafi'")]);
    store_download(&engine, "warsh-set", 1, 7);
    let vote_outstanding = || {
        let stored = resolve_stored(&engine, "warsh-set", 1, None);
        let downloaded = resolve_download(&engine, "warsh-set", 1, 7, None);
        assert_eq!(stored.mode, downloaded.mode);
        assert_eq!(stored.needs_set_class, downloaded.needs_set_class);
        (stored.mode, stored.needs_set_class)
    };
    assert_eq!(
        vote_outstanding(),
        (FfiTimingNumberingMode::Disabled, true),
        "nobody has voted yet"
    );

    engine
        .timing_complete_set_vote("warsh-set".to_owned(), None, true)
        .expect("vote timed out");
    // Storing another surah makes the next lookup number Al-Fatihah from scratch.
    store_download(&engine, "warsh-set", 112, 4);
    assert_eq!(
        vote_outstanding(),
        (FfiTimingNumberingMode::Disabled, false)
    );

    for (surah, ayahs) in WARSH_SAMPLES {
        store_download(&engine, "warsh-set", surah, ayahs);
    }
    assert_eq!(
        engine
            .timing_complete_set_vote("warsh-set".to_owned(), None, false)
            .expect("vote"),
        FfiTimingSetClass::Riwayah
    );
    store_download(&engine, "warsh-set", 113, 5);
    assert_eq!(vote_outstanding(), (FfiTimingNumberingMode::Riwayah, false));
}

/// Stored samples settle the vote on the spot, so there is nothing left to download.
#[test]
fn a_vote_settled_from_stored_samples_is_not_reported_as_outstanding() {
    let dir = TempDir::new("local_vote");
    let engine = open_engine(&dir);
    load_catalogue(&engine, &[("warsh-set", "Warsh A'n Nafi'")]);
    store_download(&engine, "warsh-set", 1, 7);
    for (surah, ayahs) in WARSH_SAMPLES {
        store_download(&engine, "warsh-set", surah, ayahs);
    }
    let mapping = resolve_stored(&engine, "warsh-set", 1, None);
    assert_eq!(mapping.mode, FfiTimingNumberingMode::Riwayah);
    assert!(!mapping.needs_set_class);
}

/// Stored samples settle the vote in the step that ends a surah. The pause that would hold the finished surah for
/// the download must go then: beside the load the apps take it for "load paused", and the next surah stays silent.
#[test]
fn a_surah_whose_vote_is_settled_on_the_device_goes_on_playing() {
    let dir = TempDir::new("vote_at_surah_end");
    let engine = open_engine(&dir);
    load_catalogue(&engine, &[("warsh-set", "Warsh A'n Nafi'")]);
    // Al-Baqarah has a count of its own in Warsh; Ali 'Imran has 200 verses in both and needs the vote.
    store_download(&engine, "warsh-set", 2, 285);
    store_download(&engine, "warsh-set", 3, 200);
    for (surah, ayahs) in WARSH_SAMPLES {
        store_download(&engine, "warsh-set", surah, ayahs);
    }
    let start = engine
        .mushaf_player_start(mushaf_request("warsh-set", 2, 280))
        .expect("start");
    assert!(audio_starts_at(&start).is_some());

    let ended = engine.mushaf_player_on_surah_ended().expect("surah ended");
    assert_eq!(ended.mushaf_state.current_surah, 3);
    assert!(audio_starts_at(&ended).is_some(), "{:?}", ended.effects);
    assert!(
        !ended.effects.iter().any(|e| matches!(
            e,
            FfiUnifiedAudioEffect::MushafPlayer {
                effect: FfiMushafPlayerEffect::PausePlayer
            }
        )),
        "{:?}",
        ended.effects
    );
}

/// Quraysh with 3 entries fits neither count, whatever the rest of the set does.
#[test]
fn a_surah_the_vote_cannot_help_never_asks_for_one() {
    let dir = TempDir::new("corrupt");
    let engine = open_engine(&dir);
    load_catalogue(&engine, &[("warsh-set", "Warsh A'n Nafi'")]);
    store_download(&engine, "warsh-set", 106, 3);
    for lookup in ["first", "cached"] {
        let mapping = resolve_stored(&engine, "warsh-set", 106, None);
        assert_eq!(mapping.mode, FfiTimingNumberingMode::Disabled, "{lookup}");
        assert!(!mapping.needs_set_class, "{lookup}");
    }
}
