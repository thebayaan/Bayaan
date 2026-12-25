//! End-to-end Rust FFI integration tests for Milestones 8 & 9 and Android IRs
//! (`IR-AND-002` & `IR-AND-003`) exercising `BayaanEngine` across all UniFFI methods.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

mod settings_and_storage;
mod widgets_and_car;

use std::error::Error;
use std::path::PathBuf;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAdhkarItemSpec, FfiAnalyticsLifecycleEvent,
    FfiAppLifecycleState, FfiAppSettingsPatch, FfiCarCompletionStatus, FfiCarTabKind,
    FfiDeepLinkPatternKind, FfiDeepLinkRoute, FfiEditionInstallState, FfiExternalLinkKind,
    FfiListeningHistoryEntry, FfiLocalTimeContext, FfiPrimaryTabId, FfiReadingAidsPatch,
    FfiReadingProgress, FfiSettingsSplitNavAction, FfiSheetClassification, FfiStoragePaths,
    FfiTargetPlatform, FfiTranslationParam, FfiWhatsNewLaunchDecision, FfiWidgetAdhkarPeriodKind,
    FfiWidgetAdhkarSessionAction, FfiWidgetBayaanNowMode, FfiWidgetKind, FfiWidgetSnapshotOptions,
    FfiWidgetThemeMode,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, LanguageCode, ReadingThemeMode, RewayahId, TextDirection, VerseKey,
};

type TestResult = Result<(), Box<dyn Error>>;

fn make_temp_dir(tag: &str) -> Result<PathBuf, Box<dyn Error>> {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let dir = std::env::temp_dir().join(format!(
        "bayaan_ffi_m8_m9_{tag}_{}_{nanos}",
        std::process::id()
    ));
    std::fs::create_dir_all(&dir)?;
    Ok(dir)
}

fn friday_time() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: "2026-12-11".to_owned(),
        local_hour: 14,
        local_weekday: 6, // Friday
        tz_offset_minutes: 0,
    }
}

fn bedtime_time() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_116_400_000,
        local_ymd: "2026-12-07".to_owned(),
        local_hour: 22,
        local_weekday: 2, // Monday night
        tz_offset_minutes: 0,
    }
}
