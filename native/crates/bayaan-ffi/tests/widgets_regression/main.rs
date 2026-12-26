// @ai-generated
//! Regression tests for the widget and car snapshots `BayaanEngine` builds. The React Native app
//! (`services/widgets` and `services/car`) is the reference for every expected value.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

mod car_uploads;
mod continue_reading;
mod now_playing;
mod suggestions;

use std::collections::BTreeSet;
use std::error::Error;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAdhkarItemSpec, FfiAppSettingsPatch, FfiAudioChannel,
    FfiCarArtwork, FfiCarIconName, FfiCarSnapshot, FfiCompleteWidgetBundle, FfiCustomReciter,
    FfiIosMigrationPaths, FfiListeningHistoryEntry, FfiLocalTimeContext, FfiMushafPlaybackRequest,
    FfiMushafSessionState, FfiPinnedReciterWidgetState, FfiReadingProgress, FfiUserUpload,
    FfiUserUploadType, FfiWidgetLastRead,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, LocalTimeContext, MushafScript, PlaybackStatus, PlayerCommand,
    RewayahId, VerseKey,
};
use rusqlite::Connection;

type TestResult = Result<(), Box<dyn Error>>;

/// Mishary Alafasi, `BUILT_IN_DEFAULT_RECITER_ID` in `store/reciterStore.ts`.
const MISHARY_ID: &str = "b3bca7d8-b004-4511-b46e-f3527f6b1f67";

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new(tag: &str) -> Result<Self, Box<dyn Error>> {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos());
        let path = std::env::temp_dir().join(format!(
            "bayaan_ffi_widgets_{tag}_{}_{nanos}",
            std::process::id()
        ));
        std::fs::create_dir_all(&path)?;
        Ok(Self { path })
    }

    fn join(&self, relative: &str) -> PathBuf {
        self.path.join(relative)
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

fn local_time(ymd: &str) -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: ymd.to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

fn widget_bundle(engine: &BayaanEngine) -> Result<FfiCompleteWidgetBundle, Box<dyn Error>> {
    engine
        .build_widget_snapshot(local_time("2026-12-11"))?
        .bundle
        .ok_or_else(|| "expected a widget bundle".into())
}

fn track(id: &str, source: AudioSourceKind, title: &str, surah: Option<u16>) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source,
        title: title.to_owned(),
        subtitle: String::new(),
        artist: "Mishary Alafasi".to_owned(),
        artwork_url: None,
        url: format!("https://cdn.example/{id}.mp3"),
        local_path: None,
        duration_ms: None,
        surah,
        ayah: None,
        reciter_id: Some(MISHARY_ID.to_owned()),
        rewayah_id: Some("mishary-hafs".to_owned()),
    }
}

// ── Default reciter (`store/reciterStore.ts` resolveDefaultReciter) ─────────

fn reciter_json(id: &str, name: &str, rewayah: &str) -> String {
    let surahs: Vec<String> = (1..=114).map(|surah| surah.to_string()).collect();
    let surahs = surahs.join(",");
    format!(
        r#"{{"id":"{id}","name":"{name}","rewayat":[{{"id":"{id}-stream","name":"{rewayah}","style":"murattal","server":"https://cdn.example/{id}","surah_total":114,"surah_list":[{surahs}]}}]}}"#
    )
}

fn engine_with_reciters(reciters: &[String]) -> Result<Arc<BayaanEngine>, Box<dyn Error>> {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(format!("[{}]", reciters.join(",")))?;
    Ok(engine)
}

fn pick_default_reciter(engine: &BayaanEngine, id: &str) -> TestResult {
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        set_default_reciter: true,
        default_reciter_id: Some(id.to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    Ok(())
}

fn car_snapshot(engine: &BayaanEngine) -> Result<FfiCarSnapshot, Box<dyn Error>> {
    Ok(engine.car_build_snapshot(local_time("2026-12-11"))?)
}
