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
mod engine_helpers;
mod engine_m5_m6_m7;
mod engine_m8_m9;
pub mod hifz_ffi;
pub mod m5_m6_m7_types;
pub mod m8_m9_types;
pub mod mushaf_native_ffi;
pub mod mushaf_types;
pub mod types;
pub mod user_v2_types;

use bayaan_models::{BayaanError, LanguageCode, MushafScript, PlaybackState, RewayahId, VerseKey};

pub use audio_types::{
    FfiAudioNotice, FfiAudioNoticeKind, FfiAudioNoticePreset, FfiAudioQueueSnapshot,
    FfiEntryAyahRange, FfiLocalTimestampsStatus, FfiMappedAyahTiming, FfiPlaybackSpeedPresets,
    FfiRawAyahTiming, FfiRepeatStudioRequest, FfiRepeatStudioSnapshot, FfiResolvedTrackRewayah,
    FfiSleepTimerPresets, FfiSurahTimingMapping, FfiTimingNumberingMode, FfiTimingSetClass,
    FfiTrackControls, FfiTrackedPositionResult, FfiWordTimingSegment,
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
pub use hifz_ffi::{
    FfiHifzAutoPageTurn, FfiHifzAyahSummary, FfiHifzEngine, FfiHifzJudgeAnswer, FfiHifzJudgePass,
    FfiHifzJudgeRequest, FfiHifzJudgeRequestLe, FfiHifzJudgeStats, FfiHifzJudgeStep,
    FfiHifzLifecycleState, FfiHifzLineWordCharSpan, FfiHifzMistakeKind, FfiHifzMistakeLogEntry,
    FfiHifzMode, FfiHifzPcmStep, FfiHifzPcmStepLe, FfiHifzPipelineConfig, FfiHifzRecitedAyah,
    FfiHifzRevealedThrough, FfiHifzSessionSummary, FfiHifzStepDiff, FfiHifzStepDiffLe,
    FfiHifzStopReason, FfiHifzTailWindows, FfiHifzVerseRef, FfiHifzWordMark, FfiHifzWordMarkKind,
    FfiHifzWordMarkStatus, FfiHifzWordState, FfiHifzWordStatus, FfiHifzWordVisibility,
    FfiIdentifyCandidate, FfiIdentifyConfig, FfiIdentifyStatus, FfiIdentifySummary,
    FfiIdentifyUpdate, FfiIdentifyWordProgress, FfiPracticeCorrectionFlag,
    FfiPracticeCorrectionKind, FfiPracticeCorrectionSource, FfiPracticeMode, FfiPracticeOutcome,
    FfiPracticeStopReason, FfiPracticeSummary, FfiPracticeTarget, FfiPracticeUpdate,
    FfiShareBasmallahPlan, FfiShareCanvasSize, FfiShareCardAspect, FfiShareCardBackground,
    FfiShareCardPalette, FfiShareCardPlan, FfiShareCardRequest, FfiShareCardTheme,
    FfiShareHeaderPlan, FfiShareLineBreak, FfiShareReadingTheme, FfiShareResolvedTheme,
    FfiShareStarburstPlacement, FfiShareTextBlockPlan, FfiShareTextMeasure, FfiShareThemeMode,
    FfiShareUrlContentType, FfiShareWatermarkPlan, FfiStudioBasmallahPlan, FfiStudioCardColors,
    FfiStudioHostMetrics, FfiStudioRewayahLabelPlan, FfiStudioShareCardPlan,
    FfiStudioShareCardRequest, FfiStudioSurahSectionPlan, FfiStudioVerseEntry,
    FfiStudioVerseTextRun, FfiStudioWatermarkPlan, FfiTilawaEngineVersion, hifz_mark_at_char,
    list_share_reading_themes, plan_share_card, plan_studio_share_card, share_adhkar_url,
    share_anchor_url, share_canvas_size, share_dhikr_url, share_extract_surah_id_from_url,
    share_format_as_text_message, share_format_citation, share_format_quran_text_citation,
    share_infer_content_type, share_mushaf_url, share_recitation_url, share_reciter_url,
    share_resolve_theme, share_starburst_path_data, share_surah_url, share_verse_url,
    studio_add_verse_marker, studio_qcf_surah_name_char, studio_share_card_colors,
    wrap_share_words,
};
pub use m5_m6_m7_types::{
    FfiActiveAdhkarSessionSummary, FfiAdhkarArabicSegment, FfiAdhkarAudioAudit,
    FfiAdhkarIllustrationSet, FfiAdhkarIllustrationTheme, FfiAdhkarPeriodSpec,
    FfiAdhkarPlayAllItem, FfiAdhkarPlayAllQueue, FfiAdhkarPlaybackMode, FfiAdhkarPlaybackSession,
    FfiAdhkarPlaybackStatus, FfiAdhkarQuranPassages, FfiAdhkarQuranSpan, FfiAdhkarSegmentKind,
    FfiAdhkarSessionEvent, FfiAdhkarTextRange, FfiAdhkarTranslationSegment,
    FfiAdhkarTranslationSegmentKind, FfiAllSurahsHeroCard, FfiAnnotatedHighlight,
    FfiAnnotationBatchBookmark, FfiAnnotationBatchChanges, FfiAnnotationBatchHighlight,
    FfiAvailableRewayatChip, FfiBayaanNowMode, FfiBrowseAllHeroCard, FfiBrowseRecitersFilter,
    FfiBuiltSurahList, FfiCanonicalRewayahEntry, FfiCatalogSearchHitReciter,
    FfiCatalogSearchHitSurah, FfiCollectionCounts, FfiContinueReadingHeroCard,
    FfiContinueReadingState, FfiDownloadDeletePlan, FfiDownloadDeleteReport, FfiDownloadQueueItem,
    FfiDownloadedSurah, FfiDownloadsListRow, FfiFlatBookmark, FfiHeroColorTheme, FfiHomeCardAction,
    FfiHomeCardActionId, FfiHomeCardOptionsInput, FfiHomeCardOptionsPlan, FfiHomeCardVariant,
    FfiHomeFeedOptions, FfiHomeHeroBundle, FfiHomePinnedItem, FfiHomePinnedKind,
    FfiHomeRecentActivityItem, FfiHomeRewayahCard, FfiHomeRichFeed, FfiHomeRichShelf,
    FfiHomeRowConfigEntry, FfiHomeShelfAction, FfiHomeShelfCardMetrics, FfiHomeShelfVariant,
    FfiHomeSituationalContext, FfiHomeSystemPlaylist, FfiIpadShelfLayout, FfiJuzHeaderSection,
    FfiLastCompletedRecitation, FfiLocalDayPart, FfiMultiVerseNote, FfiPlayAllButtonState,
    FfiQiraatTeacherInfo, FfiQuranSearchOutcome, FfiQuranTextMatchKind, FfiQuranTextSearchResult,
    FfiRandomRecitationHeroCard, FfiRandomRecitationPick, FfiRecentSearchItem,
    FfiRecentSearchItemKind, FfiReciterBrowseSortMode, FfiReciterDownloadsGroup,
    FfiReciterRemapReport, FfiResolvedAdhkarAudio, FfiResolvedAdhkarQuranPassages,
    FfiResolvedPlaylistReciter, FfiResolvedRewayatTeacherStudent, FfiSavedAdhkarHeroCard,
    FfiSearchHistoryEntry, FfiShareExtensionHandoff, FfiShareExtensionHandoffRecord,
    FfiShareExtensionMediaFile, FfiShareExtensionPostImportAction, FfiSituationalPick,
    FfiSituationalPickTarget, FfiStorageBarSegments, FfiStorageUsageBreakdownInput, FfiStringPatch,
    FfiSurahAnnotationsBundle, FfiSurahListRow, FfiSurahMeshPalette, FfiSurahRowCell,
    FfiSystemPlaylistLocalizedMeta, FfiU16Patch, FfiU64Patch, FfiUnifiedCatalogHit,
    FfiUniversalSearchResult, FfiUploadCategoryPatch, FfiUploadDeletionCascadeReport,
    FfiUploadOrphanReport, FfiUploadRecordingTypePatch, FfiUploadTypePatch,
    FfiUserUploadOrganizeUpdate,
};
pub use m8_m9_types::{
    FfiAboutSettingsMetadata, FfiAdhkarSessionActivityState, FfiAdhkarWidgetState,
    FfiAnalyticsLifecycleEvent, FfiAnalyticsLifecycleStep, FfiAnalyticsPolicyStatus,
    FfiAppLifecycleState, FfiAyahOfTheDayState, FfiBayaanNowWidgetState, FfiBedtimeWidgetConfig,
    FfiBedtimeWidgetState, FfiBundledIbnKathirMeta, FfiCarArtwork, FfiCarBrowseTarget,
    FfiCarCompletionStatus, FfiCarCoverageReport, FfiCarIconName, FfiCarItem, FfiCarItemAction,
    FfiCarJuzGroup, FfiCarList, FfiCarPlayRequest, FfiCarPlayTabBarPlan, FfiCarReciter,
    FfiCarRewayah, FfiCarSection, FfiCarSectionStyle, FfiCarSurah, FfiCarVoiceMatch,
    FfiCarVoiceMatchKind, FfiCarVoiceSearchMetadata, FfiChangelogHighlight, FfiChangelogRelease,
    FfiChangelogSectionDisplaySpec, FfiClearCacheReport, FfiCompleteWidgetBundle,
    FfiControlWidgetsBundle, FfiCreditItemSpec, FfiCreditSectionSpec, FfiDeepLinkPatternKind,
    FfiDeepLinkRoute, FfiDeepLinkSource, FfiDeepLinkThemeHint, FfiExternalLinkKind,
    FfiExternalLinkSpec, FfiFormattedStorageBytes, FfiFullChangelogDetails,
    FfiLanguagePreferenceKind, FfiLibraryShelfWidgetState, FfiLiveActivitiesBundle,
    FfiLocaleParityReport, FfiNowPlayingActivityAyah, FfiNowPlayingActivityState,
    FfiParsedDeepLink, FfiPinnedReciterRow, FfiPinnedReciterWidgetState, FfiPlannedTasbeehOp,
    FfiPlaySurahControlSnapshot, FfiPlaybackControlSnapshot, FfiPrimaryTabId, FfiPrimaryTabSpec,
    FfiReadingThemePreviewContent, FfiRecentlyPlayedWidgetShelf, FfiRegisteredSheetSpec,
    FfiResolvedExternalLinkUrls, FfiResolvedLanguagePreference, FfiSettingsSplitNavAction,
    FfiSheetCategory, FfiSheetClassification, FfiStaticAyahEntry, FfiStorageByteUnit,
    FfiStorageCategoryId, FfiStorageCategorySpec, FfiStorageUsageSummary, FfiTargetPlatform,
    FfiTasbeehReconciliationReport, FfiTelemetryConfig, FfiWhatsNewLaunchDecision,
    FfiWhatsNewPageSpec, FfiWidgetAdhkarPeriodKind, FfiWidgetAdhkarPlayback,
    FfiWidgetAdhkarSessionAction, FfiWidgetAdhkarSessionCompletion, FfiWidgetAdhkarSessionState,
    FfiWidgetAdhkarSessionStep, FfiWidgetAmbientSound, FfiWidgetArtworkRequests,
    FfiWidgetBayaanNowMode, FfiWidgetCatalogDhikr, FfiWidgetCatalogDocument,
    FfiWidgetCatalogReciter, FfiWidgetCommand, FfiWidgetCommandDrainPlan, FfiWidgetContentDocument,
    FfiWidgetCoverageReport, FfiWidgetKind, FfiWidgetLastRead, FfiWidgetLibrarySourceOption,
    FfiWidgetNowPlaying, FfiWidgetPendingEvent, FfiWidgetPlaylist, FfiWidgetReciter,
    FfiWidgetReloadCascadePlan, FfiWidgetShelfItem, FfiWidgetSituationalBundle,
    FfiWidgetSnapshotDocument, FfiWidgetSnapshotOptions, FfiWidgetSpotlightReciter,
    FfiWidgetTasbeehEntry, FfiWidgetThemeMode, FfiWidgetTrack,
};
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
pub use mushaf_types::{
    FfiAllahNameHighlightOption, FfiAllahNameSpan, FfiAutoScrollLineCue, FfiAutoScrollPlan,
    FfiAyahMedallionToken, FfiBasmalaMarker, FfiDivisionMarker, FfiDivisionMarkerKind,
    FfiKashidaStretchMetrics, FfiLineAllahNameSpans, FfiLineTajweedSpans, FfiMushafTapHit,
    FfiPageDecorations, FfiPageEdgeChrome, FfiPageRewayahDiffs, FfiPageSpread, FfiPositionedGlyph,
    FfiReadingEntry, FfiReadingPageProjection, FfiReadingSurahProjection, FfiReadingVerse,
    FfiReadingWord, FfiRendererPageBundle, FfiRendererResolution, FfiRendererShapedPageBundle,
    FfiRewayahSilahSpan, FfiRewayahTaxonomyEntry, FfiRewayahWordDiffSpan, FfiRubQuarter,
    FfiSajdahInfo, FfiSajdahMarker, FfiSajdahObligation, FfiShapedLine, FfiShapedPage,
    FfiShapedWordRun, FfiSurahBannerDescriptor, FfiTajweedRuleGroup, FfiTajweedRuleMeta,
    FfiTajweedSpan, FfiUnitKey, FfiVerseHighlightColorSpec, FfiVerseUnit, FfiVerseUnitSelection,
    FfiWordAudioTiming,
};
pub use types::{
    BayaanEngineConfig, BayaanEngineObserver, FfiAdhkarItemSpec, FfiAdhkarSessionState,
    FfiAmbientMixerState, FfiAmbientSoundId, FfiAmbientTrackState, FfiAndroidMigrationPaths,
    FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiAssetLoadReport, FfiAudioChannel,
    FfiAudioEffect, FfiAudioSessionMode, FfiAudioTransition, FfiAyahTheme, FfiAyahTiming,
    FfiCacheStats, FfiCancellationToken, FfiCarSnapshot, FfiCarTabKind, FfiEngineEvent,
    FfiHomeFeed, FfiHomeShelf, FfiHomeShelfKind, FfiIosMigrationPaths, FfiLanguageConfig,
    FfiLineAlignment, FfiLineGeometry, FfiLocalTimeContext, FfiMemoryEvictionReport, FfiMemoryTier,
    FfiMushafSessionState, FfiNavigationCommand, FfiPageBounds, FfiPageGeometry,
    FfiReadingAidsPatch, FfiReadingAidsSettings, FfiReadingProgress, FfiRect,
    FfiRemoteCapabilities, FfiRewayahMeta, FfiScriptCode, FfiSituationalSurahPrompt,
    FfiSleepTimerMode, FfiSleepTimerState, FfiStorageBreakdown, FfiStoragePaths,
    FfiSurahListSection, FfiSurahSortMode, FfiTilawaAssetManifest, FfiTimestampMeta,
    FfiTranslationParam, FfiUiFontStrategy, FfiUnifiedAudioEffect, FfiUnifiedAudioTransition,
    FfiUserDataDomain, FfiV2MigrationReport, FfiVerseGeometry, FfiVerseHighlightRect,
    FfiWidgetSnapshot, FfiWordBox, FfiWordHit, FfiWordPlaybackState,
};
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
