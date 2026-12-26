//! End-to-end tests of the engine through its FFI surface, covering:
//! 1. Phased non-blocking cold launch (`open_fast` + lazy open + `hydrate_background`)
//! 2. `BayaanEngineObserver` (`set_observer`, zero-lock callback delivery, `clear_observer`)
//! 3. `FfiCancellationToken` across hydration, reload, shaping, surah projection, search, migration
//! 4. Non-blocking Mushaf `RwLock::read`, concurrent readers, explicit `prefetch_mushaf_neighbors`,
//!    slim `FfiShapedPage`, QCF off-main-thread layout, 21 Tajweed rules & 14 Reading Themes
//! 5. Packed little-endian `Vec<u8>` FFI on `FfiHifzEngine` + invalid length validation
//! 6. Unified Audio & Mic mutual exclusion + Offline cross-surah Mushaf playback (0 CDN fetches)
//! 7. O(N) Tafseer chapter upsert, UserDb settings/analytics/search history, RecitationLog v4
//!    `added: bool` PK dismissal, Adhkar daily progress, DownloadCoordinator SHA-256 + orphan sweep,
//!    and deterministic `FfiLocalTimeContext` snapshots (Home 12 shelves, CarPlay, Widgets)

mod cold_launch;
mod fixtures;
mod hifz_and_audio;
mod mushaf_reads;
mod user_data;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineObserver, FfiAmbientSoundId, FfiAppSettingsPatch, FfiAudioChannel,
    FfiAudioSessionMode, FfiCancellationToken, FfiCarTabKind, FfiEngineEvent, FfiHifzEngine,
    FfiHifzMode, FfiHifzPipelineConfig, FfiHomeShelfKind, FfiIosMigrationPaths,
    FfiLocalTimeContext, FfiMemoryTier, FfiMushafPlaybackRequest, FfiMushafPlayerEffect,
    FfiStoragePaths, FfiSurahSortMode, FfiUnifiedAudioEffect,
};
use bayaan_models::{
    AdhkarTimeWindow, AudioSourceKind, AudioTrack, BayaanError, DownloadCommitAction, DownloadKind,
    DownloadSpec, DownloadState, LanguageCode, MushafScript, NumberingSystem, ReadingThemeMode,
    RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
    RecitationTakeRecord, RecitationWordResult, RecitationWordResultKind, RewayahId, SearchQuery,
    SearchQueryKind, VerseKey,
};
use fixtures::{create_synthetic_assets_dir, create_synthetic_search_db_file};
use rusqlite::Connection;

static TEST_DIR_SEQ: AtomicU64 = AtomicU64::new(0);

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new() -> std::io::Result<Self> {
        let seq = TEST_DIR_SEQ.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!(
            "bayaan-ffi-m1-worker-b-{}-{seq}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path)?;
        Ok(Self { path })
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

struct RecordingObserver {
    events: Arc<Mutex<Vec<FfiEngineEvent>>>,
    engine_for_reentrancy_check: Option<Arc<BayaanEngine>>,
    dropped: Arc<AtomicBool>,
}

impl Drop for RecordingObserver {
    fn drop(&mut self) {
        self.dropped.store(true, Ordering::Release);
    }
}

impl BayaanEngineObserver for RecordingObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        // Prove Rust holds ZERO engine locks across callback delivery by calling locking
        // read methods back into BayaanEngine directly from inside on_engine_event!
        if let Some(ref eng) = self.engine_for_reentrancy_check {
            let _ = eng.is_hydrated();
            let _ = eng.asset_status();
            let _ = eng.audio_unified_snapshot();
        }
        if let Ok(mut guard) = self.events.lock() {
            guard.push(event);
        }
    }
}

fn friday_afternoon_time() -> FfiLocalTimeContext {
    // 2026-04-17 is a Friday (Gregorian weekday 6 = Fri), 14:30 UTC
    FfiLocalTimeContext {
        now_unix_ms: 1_776_436_200_000,
        local_ymd: "2026-04-17".to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

fn bedtime_monday_time() -> FfiLocalTimeContext {
    // 2026-04-13 is a Monday (weekday 2), 22:00 UTC
    FfiLocalTimeContext {
        now_unix_ms: 1_776_117_600_000,
        local_ymd: "2026-04-13".to_owned(),
        local_hour: 22,
        local_weekday: 2,
        tz_offset_minutes: 0,
    }
}
