//! UniFFI foreign-function interface exporting Bayaan 4.0's Rust core to Kotlin and Swift.
//!
//! Exposes the thread-safe, panic-free [`BayaanEngine`] facade, [`FfiHifzEngine`],
//! Share Card layout planning, and lightweight stateless helper functions uniting all
//! 8 domain crates (`bayaan-quran`, `bayaan-i18n`, `bayaan-db`, `bayaan-content`,
//! `bayaan-mushaf`, `bayaan-audio`, `bayaan-hifz`, `bayaan-models`).

#![deny(clippy::unwrap_used)]

uniffi::setup_scaffolding!("bayaan_ffi");

pub mod assets;
pub mod audio_types;
pub mod content_types;
pub mod engine;
pub mod hifz;
pub mod mushaf_native_ffi;
pub mod types;
pub mod user_v2_types;

use bayaan_models::{BayaanError, LanguageCode, MushafScript, PlaybackState, RewayahId, VerseKey};

pub use audio_types::{
    FfiAudioNotice, FfiAudioNoticeKind, FfiAudioNoticePreset, FfiAudioQueueSnapshot,
    FfiAudioUnitTarget, FfiEntryAyahRange, FfiLocalTimestampsStatus, FfiMappedAyahTiming,
    FfiPlaybackSpeedPresets, FfiRawAyahTiming, FfiRepeatStudioRequest, FfiRepeatStudioSnapshot,
    FfiResolvedTrackRewayah, FfiSleepTimerPresets, FfiSurahTimingMapping, FfiTimingNumberingMode,
    FfiTimingSetClass, FfiTrackControls, FfiTrackedPositionResult, FfiWordTimingSegment,
};
pub use content_types::{
    FfiAdhkarAudioRef, FfiAdhkarCategoryGroup, FfiAdhkarSearchResults, FfiAdhkarSuperCategory,
    FfiBentoColumn, FfiCatalogApiSyncPlan, FfiCatalogKillswitchResult, FfiCatalogPollPlan,
    FfiCatalogReciter, FfiCatalogRewayahStream, FfiCatalogVersionPollDecision, FfiDhikrEntry,
    FfiEditionInstallState, FfiReciterCollectionKind, FfiRecommendedContent,
    FfiSuperCategoryAdhkar, FfiSuperCategoryDailyProgress, FfiSuperCategorySection,
    FfiSystemPlaylistSpec, FfiTafseerCatalogEntry, FfiTafseerInlineSpan, FfiTafseerSectionNode,
    FfiTafseerSpanKind, FfiTasbihProgress, FfiTasbihStats, FfiTranslationCatalogEntry,
    FfiTranslationSearchHit, FfiVerseTafseer, FfiVerseTranslation,
};
pub use engine::{BayaanEngine, FfiSavedVerse};
pub use hifz::*;
pub use mushaf_native_ffi::{
    FfiIrabBookInfo, FfiIrabBookPassages, FfiMemberReadingOverride, FfiMushafPlaybackRequest,
    FfiMushafPlaybackSnapshot, FfiMushafPlayerEffect, FfiPageThemeZebraEntry, FfiQcfCacheStats,
    FfiQcfLegacyCleanupPlan, FfiQcfLegacyCleanupReport, FfiQcfLine, FfiQcfLineType, FfiQcfPage,
    FfiQcfPlacedLine, FfiQcfTypefaceInsertResult, FfiQcfWord, FfiQcfWordHit, FfiQuranLemma,
    FfiQuranRoot, FfiQuranRootLemma, FfiReadingGroup, FfiReadingGroupKind, FfiRnBookmark,
    FfiRnEditionMeta, FfiRnHighlightEntry, FfiRnNote, FfiRnTafseerText, FfiRnTranslationText,
    FfiRootSearchHits, FfiSharedPhraseGroup, FfiWordReadingSlot, FfiWordStudyBooksTab,
    FfiWordStudyWordsTab, analyze_text_tajweed_spans, find_text_allah_name_spans,
    is_divine_name_word, layout_qcf_page, patch_qcf_font_variant, word_audio_url,
};
pub use types::*;
pub use user_v2_types::{
    FfiCategoryVerification, FfiCustomReciter, FfiDownloadPackKind, FfiDownloadPackRecord,
    FfiDownloadStatus, FfiDownloadStorageSummary, FfiFavoriteDhikr, FfiFavoriteReciter,
    FfiFavoriteSurah, FfiHighlightColor, FfiKhatmahDailyLog, FfiKhatmahPlan, FfiKhatmahPlanSummary,
    FfiListeningHistoryEntry, FfiMediaContinuityReport, FfiMigrationJournalEntry,
    FfiMigrationVerificationReport, FfiPlaylistTrack, FfiPreferenceEntry, FfiReadingStats,
    FfiRnV2FullMigrationReport, FfiUploadRecordingType, FfiUserPlaylist, FfiUserUpload,
    FfiUserUploadCategory, FfiUserUploadType, FfiWidgetPrefsKeyClassification,
};

/// Returns the crate version of the Rust core library.
#[uniffi::export]
pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_owned()
}

/// Returns the bundled SQLite engine version compiled into `bayaan-db`.
#[uniffi::export]
pub fn bundled_sqlite_version() -> String {
    bayaan_db::sqlite_version().to_owned()
}

/// Returns a default [`BayaanEngineConfig`] with all optional asset paths unset,
/// English active language, and `Standard4Gb` memory tier.
#[uniffi::export]
pub fn default_engine_config() -> BayaanEngineConfig {
    BayaanEngineConfig::default()
}

/// Parses and validates a `"<surah>:<ayah>"` string across the FFI boundary.
#[uniffi::export]
pub fn parse_verse_key(input: String) -> Result<VerseKey, BayaanError> {
    bayaan_quran::parse_verse_key(&input)
}

/// Converts a `VerseKey` into its 0-based mushaf verse index (`0..6236`).
#[uniffi::export]
pub fn verse_key_to_index(key: VerseKey) -> Result<u16, BayaanError> {
    key.to_verse_index()
}

/// Validates a Mushaf page number for a given script variant.
#[uniffi::export]
pub fn validate_mushaf_page(script: MushafScript, page: u16) -> Result<(), BayaanError> {
    bayaan_mushaf::validate_mushaf_page(script, page)
}

/// Lists all 8 supported Mushaf rewayat.
#[uniffi::export]
pub fn supported_rewayat() -> Vec<RewayahId> {
    RewayahId::ALL.to_vec()
}

/// Lists all 20 supported UI language codes.
#[uniffi::export]
pub fn supported_languages() -> Vec<LanguageCode> {
    bayaan_i18n::supported_languages()
}

/// Returns the initial idle audio playback state snapshot.
#[uniffi::export]
pub fn initial_playback_state() -> PlaybackState {
    bayaan_audio::initial_playback_state()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_exports_smoke() {
        assert_eq!(core_version(), "0.1.0");
        assert!(!bundled_sqlite_version().is_empty());

        let key = parse_verse_key("2:255".into()).expect("valid verse key");
        assert_eq!(
            key,
            VerseKey {
                surah: 2,
                ayah: 255
            }
        );
        assert_eq!(verse_key_to_index(key).expect("valid index"), 261);

        assert!(validate_mushaf_page(MushafScript::IndoPak, 604).is_ok());
        assert!(validate_mushaf_page(MushafScript::IndoPak, 605).is_err());
        assert_eq!(supported_rewayat().len(), 8);
        assert_eq!(supported_languages().len(), 20);
        assert!(initial_playback_state().active_source.is_none());
    }
}
