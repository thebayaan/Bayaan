#![deny(clippy::unwrap_used)]

mod late_timings;
mod queue_and_repeat;
mod timing_sources;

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
