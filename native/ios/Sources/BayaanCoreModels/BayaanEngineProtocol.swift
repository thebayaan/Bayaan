import Foundation

/// Protocol mirroring the generated Rust UniFFI `BayaanFFI.BayaanEngine` surface 1:1.
///
/// Production code MUST use `UniFfiBayaanEngine` (`BayaanRustBridge`) backed by Rust.
/// `PreviewBayaanEngine` is strictly `#if DEBUG` for SwiftUI `#Preview` blocks only.
public protocol BayaanEngineProtocol: BayaanAudioM4Bridge, BayaanM5M6M7Bridge, BayaanM8M9Bridge, BayaanM10MigrationBridge, AnyObject, Sendable {
    // MARK: - Lifecycle, Hydration, Observer & Memory Pressure

    func isHydrated() -> Bool
    @discardableResult
    func hydrateBackground() throws -> AssetLoadReport
    func setObserver(_ observer: any EngineObserver) throws
    func clearObserver() throws
    func onMemoryPressure() -> UInt32
    func onMemoryPressureReport() -> MemoryEvictionReport
    func cacheStats() -> MushafCacheStats

    // MARK: - Quran Catalog, Themes, Tajweed & Navigation

    func surahs() -> [SurahMeta]
    func surah(number: UInt16) throws -> SurahMeta
    func supportedRewayat() -> [RewayahId]
    func pageForVerse(script: MushafScript, verseKey: VerseKey) throws -> UInt16
    func pageForJuz(juz: UInt8, script: MushafScript) throws -> UInt16
    func parseNavigationCommand(input: String, script: MushafScript?) -> NavigationCommand?
    func readingThemeDefinitions() -> [ReadingThemeDefinition]
    func tajweedRuleDefinitions() -> [TajweedRuleMeta]

    // MARK: - Mushaf Layout & Hit-Testing

    func loadPage(script: MushafScript, rewayah: RewayahId, pageNumber: UInt16) throws -> PageLayout
    func hitTestNormalized(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: UInt16,
        normalizedX: Float,
        normalizedY: Float
    ) throws -> WordHit?
    func prefetchPages(script: MushafScript, rewayah: RewayahId, currentPage: UInt16) throws -> [UInt16]
    func verseArabicText(rewayah: RewayahId, verseKey: VerseKey) throws -> String

    // MARK: - Search & Study

    func searchQuran(query: String, limit: UInt32, offset: UInt32) -> [SearchHit]
    func wbwForVerse(verseKey: VerseKey, language: LanguageCode?) -> [WbwWord]
    func translationForVerse(verseKey: VerseKey) -> String
    func tafseerForVerse(verseKey: VerseKey) -> String
    @discardableResult
    func importTranslationJson(editionId: String, json: String) throws -> UInt32
    @discardableResult
    func importTafseerChapterJson(editionId: String, surah: UInt16, json: String) throws -> UInt32
    /// Imports ALL paginated Quran.com v4 JSON pages (`page=1..N`) for one surah atomically (`M8-B1`).
    func importTafseerChapterPagesJson(editionId: String, surah: UInt16, pagesJson: [String]) throws -> UInt32
    /// Extracts `pagination.next_page` from one Quran.com v4 chapter tafseer JSON page (`M8-B1`).
    func tafseerChapterNextPage(pageJson: String) throws -> UInt32?

    // MARK: - Reciters, System Playlists & URL Builders

    func searchReciters(
        query: String?,
        rewayahFilter: String?,
        styleFilter: RecitationStyleKind?,
        favoritesOnly: Bool
    ) throws -> [CatalogReciter]
    func reciter(id: String) throws -> CatalogReciter?
    func reciterCollections(kind: ReciterCollectionKind, limit: UInt32?) throws -> [CatalogReciter]
    func listSystemPlaylists() -> [SystemPlaylistSpec]
    func buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UInt16) throws -> String
    func buildSurahAudioUrlFromServer(serverUrl: String, rewayatId: String, surah: UInt16) throws -> String
    func buildTimestampsCdnUrl(rewayahId: String, surah: UInt16) throws -> String
    func buildWbwWordAudioUrl(surah: UInt16, ayah: UInt16, position: UInt16) throws -> String
    @discardableResult
    func loadRecitersJson(_ json: String) throws -> UInt32
    @discardableResult
    func applyReciterMerges() throws -> UInt32
    @discardableResult
    func catalogCheckVersion(remoteVersion: String) throws -> Bool
    func catalogLastSeenVersion() throws -> String?
    func catalogPlanVersionPoll(
        endpointUrl: String?,
        lastPolledAtMs: Int64?,
        nowMs: Int64
    ) -> CatalogPollPlanModel
    func catalogEvaluateVersionPollResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogVersionPollDecisionModel
    @discardableResult
    func catalogRestoreBundledFallbackReciters() throws -> UInt32
    func catalogEvaluateKillswitchResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogKillswitchResultModel
    func catalogPlanApiSync(
        apiBaseUrl: String?,
        apiKey: String?,
        killswitchUrl: String?,
        lastRefreshAtMs: Int64?,
        isDisrupted: Bool,
        nowMs: Int64
    ) -> CatalogApiSyncPlanModel
    func catalogBuildRecitersApiPageUrl(apiBaseUrl: String, page: UInt32, limit: UInt32) -> String?
    func catalogParseRecitersApiNextPage(pageJson: String, currentPage: UInt32) -> UInt32?

    // MARK: - Download Coordinator & Storage (`ADR-009`)

    func downloadPlanQcfFont(page: UInt16, documentsDir: String) throws -> DownloadPlanModel
    func downloadPlanQcfFontBatch(pages: [UInt16], documentsDir: String) throws -> DownloadPlanModel
    func downloadPlanTilawaModel(modelId: String, docsDir: String) throws -> DownloadPlanModel
    func downloadPlanTilawaV1Bundle(docsDir: String, includeSecondLook: Bool) -> DownloadPlanModel
    func downloadPlanTilawaV5Bundle(docsDir: String, fullTier: Bool) -> DownloadPlanModel
    func downloadPlanSurah(reciterId: String, rewayatId: String?, surah: UInt16, docsDir: String) throws -> DownloadPlanModel
    func downloadPlanSurahWithServer(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        docsDir: String
    ) throws -> DownloadPlanModel
    func downloadPlanTranslation(editionId: String, docsDir: String) throws -> DownloadPlanModel
    func downloadPlanTafseerChapter(editionId: String, surah: UInt16, docsDir: String) throws -> DownloadPlanModel
    @discardableResult
    func downloadEnqueue(spec: DownloadSpecModel) throws -> DownloadStatusModel
    @discardableResult
    func downloadEnqueuePlan(plan: DownloadPlanModel) throws -> [DownloadStatusModel]
    @discardableResult
    func downloadMarkStarted(taskId: String) throws -> DownloadStatusModel
    @discardableResult
    func downloadOnProgress(taskId: String, bytesDone: UInt64, bytesTotal: UInt64?) throws -> DownloadStatusModel?
    func downloadOnCompleted(taskId: String, headerExpectedBytes: UInt64?) throws -> DownloadCommitActionModel
    func downloadOnFailed(
        taskId: String,
        errorCode: String,
        errorMessage: String,
        httpStatus: UInt16?
    ) throws -> DownloadRetryDecisionModel
    @discardableResult
    func downloadPause(taskId: String) throws -> DownloadStatusModel
    @discardableResult
    func downloadResume(taskId: String) throws -> DownloadStatusModel
    @discardableResult
    func downloadCancel(taskId: String) throws -> DownloadStatusModel
    func downloadListTasks() throws -> [DownloadStatusModel]
    func downloadPlanOrphanSweep(docsDir: String, cachesDir: String?) throws -> OrphanSweepPlanModel
    func storageUsageBreakdown(paths: StoragePathsModel) throws -> StorageBreakdownModel
    func storageProtectedCacheExclusions() -> [String]

    // MARK: - Adhkar & Daily Progress in `UserDb`

    func adhkarCategories() -> [AdhkarCategory]
    func dhikrItems(categoryId: String) -> [DhikrItem]
    func incrementAdhkarProgress(
        dhikrKey: String,
        time: LocalTimeContext,
        targetCount: UInt32,
        wrapAtTarget: Bool
    ) throws -> AdhkarDailyEntryModel
    func getAdhkarDailySummary(time: LocalTimeContext) throws -> AdhkarDailySummaryModel
    @discardableResult
    func resetAllAdhkarForDate(_ dateYmd: String) throws -> UInt32
    func getAdhkarTimeWindow(time: LocalTimeContext) throws -> AdhkarTimeWindowKind
    func getSituationalAdhkarSuperCategory(time: LocalTimeContext) throws -> String?
    func resolveAdhkarAudio(superId: String?, dhikrId: String) throws -> AdhkarAudioRefModel?
    @discardableResult
    func toggleFavoriteDhikr(dhikrId: String, nowMs: Int64) throws -> Bool
    func listFavoriteAdhkarIds() throws -> [String]

    // MARK: - Audio Coordinator & Unified Audio / Mic Arbitration

    func audioDispatch(command: PlayerCommand) -> AudioTransition
    func audioLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) -> AudioTransition
    func audioState() -> PlaybackState
    func audioSyncPositionMs(source: AudioSourceKind, positionMs: UInt64) -> [AudioEffect]

    func setMicActive(_ active: Bool) throws -> UnifiedAudioTransition
    func audioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition
    func audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func audioUnifiedSnapshot() throws -> UnifiedAudioTransition
    func audioSetAmbient(soundId: AmbientSoundKind, volume: Float, enabled: Bool) throws -> UnifiedAudioTransition
    func audioStopAllAmbient() throws -> UnifiedAudioTransition
    func audioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition
    func audioPlayWord(verseKey: VerseKey, position: UInt16, urlOverride: String?) throws -> UnifiedAudioTransition
    func audioStopWord() throws -> UnifiedAudioTransition
    func mushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition
    func mushafPlayerProvideTimestampsJson(rewayatId: String, surah: UInt16, json: String) throws -> UnifiedAudioTransition
    func timestampsForSurah(rewayatId: String, surah: UInt16) throws -> [AyahTimingModel]
    func parseCdnTimestampsJson(surah: UInt16, json: String) throws -> [AyahTimingModel]
    func mushafPlayerPause() throws -> UnifiedAudioTransition
    func mushafPlayerResume() throws -> UnifiedAudioTransition
    func mushafPlayerStop() throws -> UnifiedAudioTransition

    // MARK: - User Data in Rust `UserDb`

    func addBookmark(_ bookmark: Bookmark)
    func removeBookmark(verseKey: VerseKey) -> Bool
    func listBookmarks() -> [Bookmark]
    func upsertNote(_ note: VerseNote)
    func getNote(for verseKey: VerseKey) -> VerseNote?
    func upsertHighlight(_ highlight: VerseHighlight)
    func highlights(forSurah surah: UInt16) -> [VerseHighlight]
    @discardableResult
    func deleteHighlight(id: String) throws -> Bool
    @discardableResult
    func deleteHighlightsForVerse(verseKey: VerseKey) throws -> UInt32

    func getAppSettings() throws -> AppSettingsSnapshotModel
    @discardableResult
    func updateAppSettings(_ patch: AppSettingsPatchModel) throws -> AppSettingsSnapshotModel
    func defaultReadingAidsForLanguage(_ language: LanguageCode) -> ReadingAidsSettingsModel
    func getReadingAidsForLanguage(_ language: LanguageCode) throws -> ReadingAidsSettingsModel
    @discardableResult
    func updateReadingAidsForLanguage(
        _ language: LanguageCode,
        patch: ReadingAidsPatchModel
    ) throws -> ReadingAidsSettingsModel
    func getMushafSessionState() throws -> MushafSessionStateModel?
    func saveMushafSessionState(_ state: MushafSessionStateModel) throws
    func getPreference(key: String) throws -> String?
    func setPreference(key: String, value: String, updatedAtMs: Int64) throws
    @discardableResult
    func deletePreference(key: String) throws -> Bool
    func whatsNewShouldShow(currentVersion: String) throws -> Bool
    func whatsNewMarkSeen(version: String) throws

    func listPlaylists() throws -> [UserPlaylistRecord]
    func createPlaylist(_ playlist: UserPlaylistRecord) throws
    @discardableResult
    func updatePlaylist(id: String, name: String, description: String?, color: String, updatedAtMs: Int64) throws -> Bool
    @discardableResult
    func deletePlaylist(id: String) throws -> Bool
    func listPlaylistTracks(playlistId: String) throws -> [PlaylistTrackRecord]
    func addPlaylistTrack(_ track: PlaylistTrackRecord) throws
    @discardableResult
    func removePlaylistItem(itemId: String) throws -> Bool
    func reorderPlaylistItems(playlistId: String, orderedItemIds: [String], updatedAtMs: Int64) throws

    func listFavoriteReciters() throws -> [FavoriteReciterRecord]
    @discardableResult
    func toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Int64) throws -> Bool
    func listFavoriteSurahs() throws -> [FavoriteSurahRecord]
    @discardableResult
    func toggleFavoriteSurah(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool
    func listListeningHistory(limit: UInt32) throws -> [ListeningHistoryRecord]
    func recordListeningHistory(_ entry: ListeningHistoryRecord, incrementPlays: Bool) throws
    @discardableResult
    func clearListeningHistory() throws -> UInt32
    func listUserUploads() throws -> [UserUploadRecord]
    func upsertUserUpload(_ upload: UserUploadRecord) throws
    @discardableResult
    func deleteUserUpload(id: String) throws -> Bool
    func searchHistoryList(scope: String) throws -> [String]
    @discardableResult
    func searchHistoryPush(scope: String, query: String) throws -> [String]
    func searchHistoryClear(scope: String) throws

    // MARK: - Localization

    func setLanguage(_ language: LanguageCode)
    func currentLanguage() -> LanguageCode
    func translate(_ key: String) -> String
    func translateWith(key: String, params: [TranslationParam]) -> String
    func translatePlural(key: String, count: Int64, params: [TranslationParam]) -> String
    func formatNumber(_ value: Int64) -> String
    func supportedLanguages() -> [LanguageCode]
    func languageConfigs() -> [LanguageConfigModel]
    func recommendedContent(for language: LanguageCode) throws -> RecommendedContentModel
}

/// Extended M4 live Rust audio, `TimingNumberingService`, offline `timestamps_v5.db` cache,
/// queue/shuffle/repeat, sleep timer, Adhkar session, CarPlay, and notice bridge.
///
/// Implemented directly on `UniFfiBayaanEngine` in `BayaanRustBridge/UniFfiBayaanEngine.swift`
/// (and on `#if DEBUG PreviewBayaanEngine`) with zero silent protocol fallback defaults.
public protocol BayaanAudioM4Bridge: AnyObject, Sendable {
    // Full M4 Unified Audio Operations
    func m4SetMicActive(_ active: Bool) throws -> UnifiedAudioTransition
    func m4AudioUnifiedSnapshot() throws -> UnifiedAudioTransition
    func m4AudioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition
    func m4AudioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: UInt64
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioSetAmbient(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioStopAllAmbient() throws -> UnifiedAudioTransition
    func m4AudioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition
    func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition
    func m4AudioOnWordEnded() throws -> UnifiedAudioTransition

    // Queue, Shuffle, Repeat & Verse Repeat Range
    func m4AudioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel
    func m4AudioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition
    func m4AudioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition
    func m4AudioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition
    func m4AudioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition
    func m4AudioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition
    func m4AudioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition
    func m4AudioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition
    func m4AudioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition
    func m4AudioCycleRepeatMode() throws -> UnifiedAudioTransition
    func m4AudioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel
    func m4AudioRepeatStudioStop() throws -> UnifiedAudioTransition
    func m4AudioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel
    func m4AudioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition

    // Mushaf Ayah-by-Ayah & Offline Cross-Surah Player
    func m4MushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition
    func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition
    func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition
    func m4MushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition
    func m4MushafPlayerNextVerse() throws -> UnifiedAudioTransition
    func m4MushafPlayerPreviousVerse() throws -> UnifiedAudioTransition
    func m4MushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition
    func m4MushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition
    func m4MushafPlayerPause() throws -> UnifiedAudioTransition
    func m4MushafPlayerResume() throws -> UnifiedAudioTransition
    func m4MushafPlayerStop() throws -> UnifiedAudioTransition

    // Offline `timestamps_v5.db` Cache & `TimingNumberingService`
    func m4ConfigureTimestampsCacheDb(dbPath: String) throws
    func m4TimestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String
    ) throws -> UInt32
    func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool
    func m4TimestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel
    func m4TimestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel]
    func m4TimingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: UInt16,
        timings: [AyahTimingModel]
    ) throws -> SurahTimingMappingModel
    func m4TimingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel
    func m4TimingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel?
    func m4TimingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> MappedAyahTimingModel?
    func m4TimingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> TrackedPositionResultModel
    func m4TimingLookupWordAtPosition(
        segments: [WordTimingSegmentModel],
        positionMs: UInt64
    ) -> WordTimingSegmentModel?
    func m4TimingIsInBasmalaIntro(
        surah: UInt16,
        timings: [RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool
    func m4TimingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> RawAyahTimingModel?
    func m4TimingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> EntryAyahRangeModel?
    func m4TimingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16]
    func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16]
    func m4TimingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> TimingSetClassKind
    func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String?
    func m4TimingGetRememberedRewayah(rewayatId: String) -> String?
    func m4TimingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> TimingSetClassKind?

    // CarPlay, Presets, Sleep Timer Highlight & Rewayah Notices
    func m4AudioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition
    func m4AudioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition
    func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition?
    func m4AudioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel
    func m4AudioSleepTimerPresets() -> SleepTimerPresetsModel
    func m4AudioSelectedSleepTimerOption() throws -> String?
    func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel
    func m4AudioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition

    // Non-Hafs Rewayah Verse Units & Surah Reading Projection for Follow-Along `PlayerQuranView`
    func m4RewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel]
    func m4PlayerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel]
}

public extension BayaanEngineProtocol {
    /// Looks up the Rust-sourced [`LanguageConfigModel`] for `language` (falling back to English).
    func languageConfig(for language: LanguageCode) -> LanguageConfigModel {
        let all = languageConfigs()
        if let found = all.first(where: { $0.code == language }) {
            return found
        }
        return all.first ?? LanguageConfigModel(
            code: language,
            bcp47: language.rawValue,
            endonym: language.endonym,
            englishName: language.rawValue.uppercased(),
            direction: language.direction,
            script: language.isRTL ? .arab : .latn,
            uiFont: language.isRTL ? .plexSansArabic : .manrope,
            allowsLetterSpacing: !language.isRTL,
            scriptNameIsArabic: language == .ar,
            understandsArabic: language == .ar,
            recommendedTranslationId: language == .ar ? nil : "saheeh",
            recommendedTafseerId: language == .ar ? "16" : "169"
        )
    }

    /// Looks up a canonical [`ReadingThemeDefinition`] by ID from Rust's 14-theme registry.
    func readingTheme(id: String) -> ReadingThemeDefinition? {
        readingThemeDefinitions().first(where: { $0.id == id })
    }

    /// Resolves exact renderer compatibility, 604-page bound, and Hafs-only gating metadata.
    func resolveMushafRenderer(renderer: MushafRenderer, rewayah: RewayahId) -> RendererResolutionModel {
        RendererResolutionModel.localDefault(renderer: renderer, rewayah: rewayah)
    }

    /// Canonical 1-based word-only Hafs WBW audio URL delegating to Rust (`wordAudio.ts:6-31`).
    func wordAudioUrl(surah: UInt16, ayah: UInt16, wordPosition: UInt16) throws -> String {
        try buildWbwWordAudioUrl(surah: surah, ayah: ayah, position: wordPosition)
    }

    // MARK: - Stage 4A Rust Audio, TimingNumberingService, Offline Timestamps & RepeatStudio Facade
    // Zero silent fallback defaults: `BayaanEngineProtocol` inherits `BayaanAudioM4Bridge`,
    // so every call forwards directly to the concrete Rust implementation (`UniFfiBayaanEngine`).

    func setMicActiveM4(_ active: Bool) throws -> UnifiedAudioTransition {
        try m4SetMicActive(active)
    }

    func audioUnifiedSnapshotM4() throws -> UnifiedAudioTransition {
        try m4AudioUnifiedSnapshot()
    }

    func audioUnifiedDispatchM4(command: PlayerCommand) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedDispatch(command: command)
    }

    func audioUnifiedLoadQueueM4(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    func audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32 = 0,
        autoPlay: Bool = true
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedStartAdhkarSession(
            categoryId: categoryId,
            categoryTitle: categoryTitle,
            items: items,
            startIndex: startIndex,
            autoPlay: autoPlay
        )
    }

    func audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: UInt64
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedSyncPositionMs(source: source, positionMs: positionMs)
    }

    func audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnTrackReady(source: source, durationMs: durationMs)
    }

    func audioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnTrackEnded(source: source)
    }

    func audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnLoadFailed(source: source, errorMessage: errorMessage)
    }

    func audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnBuffering(source: source, buffering: buffering)
    }

    func audioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnExternalPause(source: source)
    }

    func audioSetAmbientM4(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioSetAmbient(soundId: soundId, volume: volume, enabled: enabled)
    }

    func audioStopAllAmbientM4() throws -> UnifiedAudioTransition {
        try m4AudioStopAllAmbient()
    }

    func audioSetSleepTimerM4(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        try m4AudioSetSleepTimer(mode: mode)
    }

    func audioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioOnSleepTimerTick(elapsedMs: elapsedMs)
    }

    func audioOnWordEnded() throws -> UnifiedAudioTransition {
        try m4AudioOnWordEnded()
    }

    func audioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel {
        try m4AudioQueueSnapshot(source: source)
    }

    func audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition {
        try m4AudioQueuePlayNext(source: source, track: track)
    }

    func audioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition {
        try m4AudioQueueAdd(source: source, tracks: tracks)
    }

    func audioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition {
        try m4AudioQueueRemove(source: source, index: index)
    }

    func audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4AudioQueueReorder(source: source, fromIndex: fromIndex, toIndex: toIndex)
    }

    func audioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioQueueJumpTo(source: source, index: index, autoPlay: autoPlay)
    }

    func audioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueClear(source: source)
    }

    func audioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueClearUpNext(source: source)
    }

    func audioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioQueueShuffle(source: source, seed: seed)
    }

    func audioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        try m4AudioQueueUnshuffle(source: source)
    }

    func audioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        try m4AudioQueueShuffleUpNext(source: source, seed: seed)
    }

    func audioCycleRepeatMode() throws -> UnifiedAudioTransition {
        try m4AudioCycleRepeatMode()
    }

    func audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4AudioSetVerseRepeatRange(source: source, start: start, end: end, remainingRepeats: remainingRepeats)
    }

    func audioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioStart(request)
    }

    @discardableResult
    func audioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel {
        try m4AudioRepeatStudioSetTimings(
            surah: surah,
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName,
            rawTimings: rawTimings
        )
    }

    func audioRepeatStudioStop() throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioStop()
    }

    func audioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel {
        try m4AudioRepeatStudioSnapshot()
    }

    func audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition {
        try m4AudioRepeatStudioTick(
            source: source,
            positionMs: positionMs,
            nowMs: nowMs,
            enforceSeekSettle: enforceSeekSettle
        )
    }

    func mushafPlayerStartM4(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        try m4MushafPlayerStart(request)
    }

    func mushafPlayerProvideTimestampsJsonM4(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json)
    }

    func mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerCompleteTimingVote(rewayatId: rewayatId, timedOut: timedOut)
    }

    func mushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRepeatCounts(verseRepeat: verseRepeat, rangeRepeat: rangeRepeat)
    }

    func mushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRange(
            rangeStartSurah: rangeStartSurah,
            rangeStartAyah: rangeStartAyah,
            rangeEndSurah: rangeEndSurah,
            rangeEndAyah: rangeEndAyah
        )
    }

    func mushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition {
        try m4MushafPlayerOnLoadFailed(errorMessage: errorMessage)
    }

    func mushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition {
        try m4MushafPlayerTick(positionMs: positionMs)
    }

    func mushafPlayerNextVerse() throws -> UnifiedAudioTransition {
        try m4MushafPlayerNextVerse()
    }

    func mushafPlayerPreviousVerse() throws -> UnifiedAudioTransition {
        try m4MushafPlayerPreviousVerse()
    }

    func mushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition {
        try m4MushafPlayerOnSurahEnded()
    }

    func mushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        try m4MushafPlayerSetRate(rate)
    }

    func mushafPlayerPauseM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerPause()
    }

    func mushafPlayerResumeM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerResume()
    }

    func mushafPlayerStopM4() throws -> UnifiedAudioTransition {
        try m4MushafPlayerStop()
    }

    func configureTimestampsCacheDb(dbPath: String) throws {
        try m4ConfigureTimestampsCacheDb(dbPath: dbPath)
    }

    @discardableResult
    func timestampsCacheSurahJson(
        rewayatId: String,
        surah: UInt16,
        json: String,
        source: String = "r2"
    ) throws -> UInt32 {
        try m4TimestampsCacheSurahJson(rewayatId: rewayatId, surah: surah, json: json, source: source)
    }

    func timestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool {
        m4TimestampsIsSurahCachedLocally(rewayatId: rewayatId, surah: surah)
    }

    func timestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel {
        m4TimestampsLocalSurahStatus(rewayatId: rewayatId, surah: surah)
    }

    func timestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel] {
        try m4TimestampsRawForSurah(rewayatId: rewayatId, surah: surah)
    }

    func timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: UInt16,
        timings: [AyahTimingModel]
    ) throws -> SurahTimingMappingModel {
        try m4TimingMapHafsToRewayah(rewayah: rewayah, surah: surah, timings: timings)
    }

    func timingResolveSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel {
        try m4TimingResolveSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            timingsJson: timingsJson,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: UInt16,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> SurahTimingMappingModel? {
        try m4TimingResolveLocalSurahNumbering(
            rewayatId: rewayatId,
            surah: surah,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingLookupAyahAtPosition(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> MappedAyahTimingModel? {
        try m4TimingLookupAyahAtPosition(
            rewayatId: rewayatId,
            surah: surah,
            positionMs: positionMs,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingTrackPositionCached(
        rewayatId: String,
        surah: UInt16,
        positionMs: UInt64,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId
    ) throws -> TrackedPositionResultModel {
        try m4TimingTrackPositionCached(
            rewayatId: rewayatId,
            surah: surah,
            positionMs: positionMs,
            reciterRewayahName: reciterRewayahName,
            mushafRewayah: mushafRewayah
        )
    }

    func timingLookupWordAtPosition(
        segments: [WordTimingSegmentModel],
        positionMs: UInt64
    ) -> WordTimingSegmentModel? {
        m4TimingLookupWordAtPosition(segments: segments, positionMs: positionMs)
    }

    func timingIsInBasmalaIntro(
        surah: UInt16,
        timings: [RawAyahTimingModel],
        positionMs: UInt64
    ) -> Bool {
        m4TimingIsInBasmalaIntro(surah: surah, timings: timings, positionMs: positionMs)
    }

    func timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> RawAyahTimingModel? {
        try m4TimingStartEntryForHafsAyah(
            rewayatId: rewayatId,
            surah: surah,
            hafsAyah: hafsAyah,
            reciterRewayahName: reciterRewayahName
        )
    }

    func timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: UInt16,
        hafsAyah: UInt16,
        reciterRewayahName: String?
    ) throws -> EntryAyahRangeModel? {
        try m4TimingEntryRangeForHafsAyah(
            rewayatId: rewayatId,
            surah: surah,
            hafsAyah: hafsAyah,
            reciterRewayahName: reciterRewayahName
        )
    }

    func timingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16] {
        m4TimingDiscriminatingSampleSurahs(rewayah: rewayah)
    }

    func timingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] {
        m4TimingMissingSampleSurahs(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    @discardableResult
    func timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Bool
    ) throws -> TimingSetClassKind {
        try m4TimingCompleteSetVote(
            rewayatId: rewayatId,
            reciterRewayahName: reciterRewayahName,
            timedOut: timedOut
        )
    }

    @discardableResult
    func timingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? {
        try m4TimingRememberRewayah(rewayatId: rewayatId, rewayahName: rewayahName)
    }

    func timingGetRememberedRewayah(rewayatId: String) -> String? {
        m4TimingGetRememberedRewayah(rewayatId: rewayatId)
    }

    func timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?
    ) -> TimingSetClassKind? {
        m4TimingKnownSetClass(rewayatId: rewayatId, reciterRewayahName: reciterRewayahName)
    }

    func audioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition {
        try m4AudioSetCarMode(enabled)
    }

    func audioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition {
        try m4AudioSetCarAyahLabel(label)
    }

    func audioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition? {
        try m4AudioSkipMushafVerseIfHeld(forward: forward)
    }

    func audioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel {
        m4AudioPlaybackSpeedPresets()
    }

    func audioSleepTimerPresets() -> SleepTimerPresetsModel {
        m4AudioSleepTimerPresets()
    }

    func audioSelectedSleepTimerOption() throws -> String? {
        try m4AudioSelectedSleepTimerOption()
    }

    func audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel {
        m4AudioResolveTrackRewayah(
            rewayahName: rewayahName,
            rawRewayahId: rawRewayahId,
            hadExplicitRewayah: hadExplicitRewayah
        )
    }

    func audioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition {
        try m4AudioReportSavedRewayahFallback(fromRewayah: fromRewayah)
    }

    func rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel] {
        try m4RewayahVerseUnitsForSurah(rewayah: rewayah, surah: surah)
    }

    func playerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel] {
        try m4PlayerRewayahSurahVerses(rewayah: rewayah, surah: surah)
    }
}

#if DEBUG
/// Pure-Swift in-memory preview harness strictly for `#if DEBUG` SwiftUI Previews and isolated tests.
/// Production code MUST NOT construct or reference `PreviewBayaanEngine`.
public final class PreviewBayaanEngine: BayaanEngineProtocol, @unchecked Sendable {
    private let lock = NSLock()

    private let maxCachedPages: Int
    private var cachedPages: [String: PageLayout] = [:]
    private var cacheOrder: [String] = []
    private var activePageKey: String?
    private var cacheHits: UInt64 = 0
    private var cacheMisses: UInt64 = 0
    private var cacheEvictions: UInt64 = 0

    private var activeLanguage: LanguageCode
    private var bookmarks: [VerseKey: Bookmark] = [:]
    private var notes: [VerseKey: VerseNote] = [:]
    private var highlights: [VerseKey: VerseHighlight] = [:]
    private var settings = AppSettingsSnapshotModel()
    private var mushafSession: MushafSessionStateModel?
    private var preferences: [String: String] = [:]
    private var lastSeenVersion: String?
    private var playlists: [UserPlaylistRecord] = []
    private var playlistTracks: [String: [PlaylistTrackRecord]] = [:]
    private var favoriteReciters: [FavoriteReciterRecord] = []
    private var favoriteSurahs: [FavoriteSurahRecord] = []
    private var favoriteAdhkar: Set<String> = []
    private var listeningHistory: [ListeningHistoryRecord] = []
    private var uploads: [UserUploadRecord] = []
    private var searchHistory: [String: [String]] = [:]
    private var adhkarEntries: [String: AdhkarDailyEntryModel] = [:]
    private var downloadTasks: [String: DownloadStatusModel] = [:]
    private weak var observer: (any EngineObserver)?

    // Deterministic audio state
    private var activeSource: AudioSourceKind?
    private var micActive: Bool = false
    private var status: PlaybackStatus = .idle
    private var queues: [AudioSourceKind: [AudioTrack]] = [:]
    private var unshuffledQueues: [AudioSourceKind: [AudioTrack]] = [:]
    private var shuffledSources: Set<AudioSourceKind> = []
    private var indices: [AudioSourceKind: Int] = [:]
    private var positionMs: UInt64 = 0
    private var playbackRate: Float = 1.0
    private var repeatMode: RepeatMode = .off
    private var sleepTimer: SleepTimerStateModel?
    private var carMode: Bool = false
    private var carAyahLabel: String?

    private let allSurahs: [SurahMeta]
    private let categories: [AdhkarCategory]
    private let adhkarByCategory: [String: [DhikrItem]]

    public init(
        initialLanguage: LanguageCode = .en,
        maxCachedPages: Int = 6
    ) {
        self.activeLanguage = initialLanguage
        self.maxCachedPages = max(1, maxCachedPages)
        self.allSurahs = Self.buildCanonicalSurahs()
        self.categories = Self.buildAdhkarCategories()
        self.adhkarByCategory = Self.buildAdhkarItems()
    }

    // MARK: - Lifecycle & Observer

    public func isHydrated() -> Bool { true }

    @discardableResult
    public func hydrateBackground() throws -> AssetLoadReport {
        AssetLoadReport(localesLoaded: true)
    }

    public func setObserver(_ observer: any EngineObserver) throws {
        lock.withLock { self.observer = observer }
    }

    public func clearObserver() throws {
        lock.withLock { self.observer = nil }
    }

    public func onMemoryPressureReport() -> MemoryEvictionReport {
        let evicted = onMemoryPressure()
        return MemoryEvictionReport(
            evictedPages: evicted,
            freedBytesEstimate: UInt64(evicted) * 48_000
        )
    }

    // MARK: - Quran Catalog, Themes & Navigation

    public func surahs() -> [SurahMeta] { allSurahs }

    public func surah(number: UInt16) throws -> SurahMeta {
        guard (1...114).contains(number) else {
            throw BayaanError.invalidSurah(surah: number)
        }
        return allSurahs[Int(number - 1)]
    }

    public func supportedRewayat() -> [RewayahId] { RewayahId.allCases }

    public func pageForVerse(script: MushafScript, verseKey: VerseKey) throws -> UInt16 {
        guard (1...114).contains(verseKey.surah) else {
            throw BayaanError.invalidSurah(surah: verseKey.surah)
        }
        let maxAyah = QuranCatalog.verseCount(forSurah: verseKey.surah)
        guard (1...maxAyah).contains(verseKey.ayah) else {
            throw BayaanError.invalidAyah(surah: verseKey.surah, ayah: verseKey.ayah, maxAyah: maxAyah)
        }
        if verseKey == VerseKey(surah: 2, ayah: 255) {
            return 42
        }
        let meta = allSurahs[Int(verseKey.surah - 1)]
        return meta.startPage
    }

    public func pageForJuz(juz: UInt8, script: MushafScript) throws -> UInt16 {
        _ = script
        guard (1...30).contains(juz) else {
            throw BayaanError.invalidArgument(message: "juz must be 1..=30")
        }
        let madaniStarts: [UInt16] = [
            1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
            201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
            402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
        ]
        return madaniStarts[Int(juz - 1)]
    }

    public func parseNavigationCommand(input: String, script: MushafScript?) -> NavigationCommand? {
        let trimmed = foldArabicDigits(input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if let key = try? VerseKey.parse(trimmed) { return .verse(key) }
        for prefix in ["page ", "p ", "p.", "صفحة "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let page = UInt16(rest), page >= 1, page <= (script?.totalPages ?? 604) {
                return .page(page)
            }
        }
        for prefix in ["juz ", "جزء "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let juz = UInt8(rest), (1...30).contains(juz) { return .juz(juz) }
        }
        for prefix in ["hizb ", "حزب "] where lower.hasPrefix(prefix) {
            let rest = String(lower.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            if let hizb = UInt8(rest), (1...60).contains(hizb) { return .hizb(hizb) }
        }
        if let match = allSurahs.first(where: { $0.name.lowercased() == lower || $0.nameArabic == trimmed }) {
            return .surah(match.id)
        }
        return nil
    }

    public func readingThemeDefinitions() -> [ReadingThemeDefinition] {
        BayaanReadingTheme.allCases.map { theme in
            ReadingThemeDefinition(
                id: theme.rawValue,
                name: theme.displayName,
                nameKey: "content:readingThemes.\(theme.rawValue)",
                mode: theme.mode,
                isDark: theme.isDark,
                pairedThemeId: theme.pairedCounterpart.rawValue,
                backgroundHex: theme.isDark ? "#050b10" : "#f4f3ec",
                backgroundSecondaryHex: theme.isDark ? "#06151C" : "#edebe3",
                textHex: theme.isDark ? "#ffffff" : "#06151C",
                textSecondaryHex: theme.isDark ? "#B0B0B0" : "#052c39",
                cardHex: theme.isDark ? "#050b10" : "#dcdeda",
                accentHex: theme.isDark ? "#38bdf8" : "#0a7ea4",
                highlightTintHex: "#FFF3B0",
                bookmarkTintHex: "#40BEBE",
                backgroundArgb: theme.isDark ? 0xFF05_0B10 : 0xFFF4_F3EC,
                backgroundSecondaryArgb: theme.isDark ? 0xFF06_151C : 0xFFED_EBE3,
                textArgb: theme.isDark ? 0xFFFF_FFFF : 0xFF06_151C,
                textSecondaryArgb: theme.isDark ? 0xFFB0_B0B0 : 0xFF05_2C39,
                cardArgb: theme.isDark ? 0xFF05_0B10 : 0xFFDC_DEDA,
                accentArgb: theme.isDark ? 0xFF38_BDF8 : 0xFF0A_7EA4,
                highlightTintArgb: 0x4DFF_F3B0
            )
        }
    }

    public func tajweedRuleDefinitions() -> [TajweedRuleMeta] { [] }

    // MARK: - Mushaf Layout, Hit-Testing & Bounded Cache

    public func loadPage(script: MushafScript, rewayah: RewayahId, pageNumber: UInt16) throws -> PageLayout {
        let maxPage = script.totalPages
        guard (1...maxPage).contains(pageNumber) else {
            throw BayaanError.invalidPage(page: pageNumber, maxPage: maxPage)
        }
        let key = "\(script.rawValue):\(rewayah.rawValue):\(pageNumber)"
        return lock.withLock {
            activePageKey = key
            if let hit = cachedPages[key] {
                cacheHits += 1
                touchLRU(key)
                return hit
            }
            cacheMisses += 1
            let built = Self.buildSamplePage(script: script, rewayah: rewayah, pageNumber: pageNumber)
            insertLRU(key: key, layout: built)
            return built
        }
    }

    public func hitTestNormalized(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: UInt16,
        normalizedX: Float,
        normalizedY: Float
    ) throws -> WordHit? {
        guard (0.0...1.0).contains(normalizedX), (0.0...1.0).contains(normalizedY) else { return nil }
        let page = try loadPage(script: script, rewayah: rewayah, pageNumber: pageNumber)
        guard !page.lines.isEmpty else { return nil }
        let lineHeight = 1.0 / Float(page.lines.count)
        let lineIdx = min(page.lines.count - 1, max(0, Int(normalizedY / lineHeight)))
        let line = page.lines[lineIdx]
        guard !line.words.isEmpty else { return nil }
        let wordWidth = 1.0 / Float(line.words.count)
        let rtlPosition = 1.0 - normalizedX
        let wordIdx = min(line.words.count - 1, max(0, Int(rtlPosition / wordWidth)))
        let word = line.words[wordIdx]
        let rectX = 1.0 - Float(wordIdx + 1) * wordWidth
        let rectY = Float(lineIdx) * lineHeight
        return WordHit(
            wordId: word.id,
            verseKey: word.verseKey,
            position: word.position,
            lineNumber: line.lineNumber,
            isAyahEnd: word.isAyahEnd,
            rect: MushafRect(x: rectX, y: rectY, width: wordWidth, height: lineHeight)
        )
    }

    public func prefetchPages(script: MushafScript, rewayah: RewayahId, currentPage: UInt16) throws -> [UInt16] {
        let total = script.totalPages
        guard (1...total).contains(currentPage) else {
            throw BayaanError.invalidPage(page: currentPage, maxPage: total)
        }
        var window: [UInt16] = []
        if currentPage > 1 { window.append(currentPage - 1) }
        window.append(currentPage)
        if currentPage < total { window.append(currentPage + 1) }
        for page in window { _ = try loadPage(script: script, rewayah: rewayah, pageNumber: page) }
        lock.withLock { activePageKey = "\(script.rawValue):\(rewayah.rawValue):\(currentPage)" }
        return window
    }

    public func verseArabicText(rewayah: RewayahId, verseKey: VerseKey) throws -> String {
        let words = wbwForVerse(verseKey: verseKey, language: nil)
        return words.map(\.textUthmani).joined(separator: " ")
    }

    public func onMemoryPressure() -> UInt32 {
        lock.withLock {
            guard let active = activePageKey, let keep = cachedPages[active] else {
                let count = UInt32(cachedPages.count)
                cachedPages.removeAll()
                cacheOrder.removeAll()
                cacheEvictions += UInt64(count)
                return count
            }
            let evicted = UInt32(max(0, cachedPages.count - 1))
            cachedPages = [active: keep]
            cacheOrder = [active]
            cacheEvictions += UInt64(evicted)
            return evicted
        }
    }

    public func cacheStats() -> MushafCacheStats {
        lock.withLock {
            MushafCacheStats(
                hits: cacheHits,
                misses: cacheMisses,
                evictions: cacheEvictions,
                livePages: UInt32(cachedPages.count),
                capacity: UInt32(maxCachedPages),
                estimatedBytes: UInt64(cachedPages.count * 48_000)
            )
        }
    }

    private func touchLRU(_ key: String) {
        if let idx = cacheOrder.firstIndex(of: key) { cacheOrder.remove(at: idx) }
        cacheOrder.append(key)
    }

    private func insertLRU(key: String, layout: PageLayout) {
        cachedPages[key] = layout
        touchLRU(key)
        while cacheOrder.count > maxCachedPages {
            let oldest = cacheOrder.removeFirst()
            if oldest != activePageKey {
                cachedPages.removeValue(forKey: oldest)
                cacheEvictions += 1
            } else if !cacheOrder.isEmpty {
                let second = cacheOrder.removeFirst()
                cachedPages.removeValue(forKey: second)
                cacheOrder.append(oldest)
                cacheEvictions += 1
            }
        }
    }

    // MARK: - Search & Study

    public func searchQuran(query: String, limit: UInt32, offset: UInt32) -> [SearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        let corpus: [SearchHit] = [
            SearchHit(
                verseKey: VerseKey(surah: 1, ayah: 1),
                arabicSnippet: "بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ",
                translationSnippet: "In the name of Allah, the Entirely Merciful, the Especially Merciful.",
                pageNumber: 1,
                score: 100
            ),
            SearchHit(
                verseKey: VerseKey(surah: 2, ayah: 255),
                arabicSnippet: "ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ ٱلْحَىُّ ٱلْقَيُّومُ",
                translationSnippet: "Allah — there is no deity except Him, the Ever-Living, the Sustainer of all existence.",
                pageNumber: 42,
                score: 98
            ),
        ]
        let filtered = corpus.filter {
            $0.arabicSnippet.localizedCaseInsensitiveContains(q)
                || $0.translationSnippet.localizedCaseInsensitiveContains(q)
                || $0.verseKey.keyString.contains(q)
        }
        let start = min(Int(offset), filtered.count)
        let end = min(start + Int(limit), filtered.count)
        return Array(filtered[start..<end])
    }

    public func wbwForVerse(verseKey: VerseKey, language: LanguageCode?) -> [WbwWord] {
        [
            WbwWord(id: 1, verseKey: verseKey, position: 1, textUthmani: "بِسْمِ", translation: "In the name", transliteration: "Bismi"),
            WbwWord(id: 2, verseKey: verseKey, position: 2, textUthmani: "ٱللَّهِ", translation: "of Allah", transliteration: "Allahi"),
        ]
    }

    public func translationForVerse(verseKey: VerseKey) -> String {
        "Preview translation for \(verseKey.keyString)."
    }

    public func tafseerForVerse(verseKey: VerseKey) -> String {
        "Preview tafseer for \(verseKey.keyString)."
    }

    @discardableResult
    public func importTranslationJson(editionId: String, json: String) throws -> UInt32 { 0 }

    @discardableResult
    public func importTafseerChapterJson(editionId: String, surah: UInt16, json: String) throws -> UInt32 { 0 }
    public func importTafseerChapterPagesJson(editionId: String, surah: UInt16, pagesJson: [String]) throws -> UInt32 { 0 }
    public func tafseerChapterNextPage(pageJson: String) throws -> UInt32? { nil }

    // MARK: - Reciters & URLs

    public func searchReciters(
        query: String?,
        rewayahFilter: String?,
        styleFilter: RecitationStyleKind?,
        favoritesOnly: Bool
    ) throws -> [CatalogReciter] { [] }

    public func reciter(id: String) throws -> CatalogReciter? { nil }

    public func reciterCollections(kind: ReciterCollectionKind, limit: UInt32?) throws -> [CatalogReciter] { [] }

    public func listSystemPlaylists() -> [SystemPlaylistSpec] { [] }

    public func buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UInt16) throws -> String {
        throw BayaanError.notFound(entity: "reciter", key: reciterId)
    }

    public func buildSurahAudioUrlFromServer(serverUrl: String, rewayatId: String, surah: UInt16) throws -> String {
        let trimmed = serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(trimmed)/\(String(format: "%03d", surah)).mp3"
    }

    public func buildTimestampsCdnUrl(rewayahId: String, surah: UInt16) throws -> String {
        "https://cdn.thebayaan.com/timestamps/\(rewayahId)/\(String(format: "%03d", surah)).json?v=2"
    }

    public func buildWbwWordAudioUrl(surah: UInt16, ayah: UInt16, position: UInt16) throws -> String {
        "https://audio.qurancdn.com/wbw/\(String(format: "%03d_%03d_%03d", surah, ayah, position)).mp3"
    }

    @discardableResult
    public func loadRecitersJson(_ json: String) throws -> UInt32 { 0 }

    @discardableResult
    public func applyReciterMerges() throws -> UInt32 { 0 }

    @discardableResult
    public func catalogCheckVersion(remoteVersion: String) throws -> Bool { false }

    public func catalogLastSeenVersion() throws -> String? { nil }

    public func catalogPlanVersionPoll(
        endpointUrl: String?,
        lastPolledAtMs: Int64?,
        nowMs: Int64
    ) -> CatalogPollPlanModel {
        CatalogPollPlanModel(shouldPoll: false, endpointUrl: nil, timeoutMs: 1_500)
    }

    public func catalogEvaluateVersionPollResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogVersionPollDecisionModel {
        CatalogVersionPollDecisionModel(shouldRefetch: false, remoteVersion: nil, versionedUrl: nil)
    }

    @discardableResult
    public func catalogRestoreBundledFallbackReciters() throws -> UInt32 { 0 }

    public func catalogEvaluateKillswitchResponse(
        httpStatus: UInt16,
        body: String
    ) throws -> CatalogKillswitchResultModel {
        CatalogKillswitchResultModel(useBackendApi: true, fallbackApplied: false, activeReciterCount: 0)
    }

    public func catalogPlanApiSync(
        apiBaseUrl: String?,
        apiKey: String?,
        killswitchUrl: String?,
        lastRefreshAtMs: Int64?,
        isDisrupted: Bool,
        nowMs: Int64
    ) -> CatalogApiSyncPlanModel {
        CatalogApiSyncPlanModel(
            canFetchFromApi: false,
            shouldRefreshNow: false,
            killswitchUrl: nil,
            killswitchTimeoutMs: 3_000,
            firstPageUrl: nil,
            firstLoadTimeoutMs: 8_000,
            refreshTimeoutMs: 120_000,
            pageSize: 200
        )
    }

    public func catalogBuildRecitersApiPageUrl(apiBaseUrl: String, page: UInt32, limit: UInt32) -> String? { nil }

    public func catalogParseRecitersApiNextPage(pageJson: String, currentPage: UInt32) -> UInt32? { nil }

    // MARK: - Downloads & Storage

    public func downloadPlanQcfFont(page: UInt16, documentsDir: String) throws -> DownloadPlanModel {
        let finalPath = "\(documentsDir)/qcf-fonts/p\(page)-v4.ttf"
        let spec = DownloadSpecModel(
            taskId: "qcf-v4-p\(page)",
            kind: .qcfFont,
            url: "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p\(page).ttf",
            partPath: "\(finalPath).part",
            finalPath: finalPath,
            relativePath: "qcf-fonts/p\(page)-v4.ttf",
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        return DownloadPlanModel(
            planId: "plan-qcf-v4-p\(page)",
            kind: .qcfFont,
            specs: [spec],
            totalExpectedBytes: nil,
            legacyCleanupPatterns: ["^QCF2\\d{3}\\.ttf(\\.download)?$"]
        )
    }

    public func downloadPlanQcfFontBatch(pages: [UInt16], documentsDir: String) throws -> DownloadPlanModel {
        let specs = try pages.flatMap { try downloadPlanQcfFont(page: $0, documentsDir: documentsDir).specs }
        return DownloadPlanModel(planId: "plan-qcf-batch", kind: .qcfFont, specs: specs, totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTilawaModel(modelId: String, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tilawa-\(modelId)", kind: .tilawaModel, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTilawaV1Bundle(docsDir: String, includeSecondLook: Bool) -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tilawa-v1", kind: .tilawaModel, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTilawaV5Bundle(docsDir: String, fullTier: Bool) -> DownloadPlanModel {
        DownloadPlanModel(planId: fullTier ? "plan-tilawa-v5-full" : "plan-tilawa-v5-lite", kind: .tilawaModel, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanSurah(reciterId: String, rewayatId: String?, surah: UInt16, docsDir: String) throws -> DownloadPlanModel {
        throw BayaanError.notFound(entity: "reciter", key: reciterId)
    }

    public func downloadPlanSurahWithServer(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        docsDir: String
    ) throws -> DownloadPlanModel {
        let url = try buildSurahAudioUrlFromServer(serverUrl: serverUrl, rewayatId: rewayatId ?? "hafs", surah: surah)
        let suffix = rewayatId.map { "_\($0)" } ?? ""
        let rel = "\(String(format: "%03d", surah))_\(reciterId)\(suffix).mp3"
        let finalPath = "\(docsDir)/\(rel)"
        let spec = DownloadSpecModel(
            taskId: "surah-\(reciterId)-\(surah)",
            kind: .surahAudio,
            url: url,
            partPath: "\(finalPath).part",
            finalPath: finalPath,
            relativePath: rel,
            expectedBytes: nil,
            expectedSha256: nil,
            allowCellular: true,
            metadataJson: "{}"
        )
        return DownloadPlanModel(planId: spec.taskId, kind: .surahAudio, specs: [spec], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTranslation(editionId: String, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-tr-\(editionId)", kind: .translation, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    public func downloadPlanTafseerChapter(editionId: String, surah: UInt16, docsDir: String) throws -> DownloadPlanModel {
        DownloadPlanModel(planId: "plan-taf-\(editionId)-\(surah)", kind: .tafseerChapter, specs: [], totalExpectedBytes: nil, legacyCleanupPatterns: [])
    }

    @discardableResult
    public func downloadEnqueue(spec: DownloadSpecModel) throws -> DownloadStatusModel {
        let status = DownloadStatusModel(
            taskId: spec.taskId,
            kind: spec.kind,
            state: .pending,
            bytesDone: 0,
            bytesTotal: spec.expectedBytes,
            attempt: 0,
            retryAfterMs: nil,
            errorCode: nil,
            errorMessage: nil,
            finalPath: spec.finalPath,
            updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
        )
        lock.withLock { downloadTasks[spec.taskId] = status }
        return status
    }

    @discardableResult
    public func downloadEnqueuePlan(plan: DownloadPlanModel) throws -> [DownloadStatusModel] {
        try plan.specs.map { try downloadEnqueue(spec: $0) }
    }

    @discardableResult
    public func downloadMarkStarted(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId,
                kind: cur.kind,
                state: .downloading,
                bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal,
                attempt: cur.attempt + 1,
                retryAfterMs: nil,
                errorCode: nil,
                errorMessage: nil,
                finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadOnProgress(taskId: String, bytesDone: UInt64, bytesTotal: UInt64?) throws -> DownloadStatusModel? {
        lock.withLock {
            guard let cur = downloadTasks[taskId] else { return nil }
            let updated = DownloadStatusModel(
                taskId: cur.taskId,
                kind: cur.kind,
                state: .downloading,
                bytesDone: bytesDone,
                bytesTotal: bytesTotal ?? cur.bytesTotal,
                attempt: cur.attempt,
                retryAfterMs: nil,
                errorCode: nil,
                errorMessage: nil,
                finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    public func downloadOnCompleted(taskId: String, headerExpectedBytes: UInt64?) throws -> DownloadCommitActionModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            return .commitAtomicRename(
                partPath: "\(cur.finalPath).part",
                finalPath: cur.finalPath,
                verifiedBytes: headerExpectedBytes ?? cur.bytesDone,
                sha256Hex: ""
            )
        }
    }

    public func downloadOnFailed(taskId: String, errorCode: String, errorMessage: String, httpStatus: UInt16?) throws -> DownloadRetryDecisionModel {
        .giveUp(reason: errorMessage)
    }

    @discardableResult
    public func downloadPause(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .paused, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadResume(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .pending, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    @discardableResult
    public func downloadCancel(taskId: String) throws -> DownloadStatusModel {
        try lock.withLock {
            guard let cur = downloadTasks[taskId] else {
                throw BayaanError.notFound(entity: "download", key: taskId)
            }
            let updated = DownloadStatusModel(
                taskId: cur.taskId, kind: cur.kind, state: .cancelled, bytesDone: cur.bytesDone,
                bytesTotal: cur.bytesTotal, attempt: cur.attempt, retryAfterMs: nil,
                errorCode: nil, errorMessage: nil, finalPath: cur.finalPath,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000)
            )
            downloadTasks[taskId] = updated
            return updated
        }
    }

    public func downloadListTasks() throws -> [DownloadStatusModel] {
        lock.withLock { Array(downloadTasks.values) }
    }

    public func downloadPlanOrphanSweep(docsDir: String, cachesDir: String?) throws -> OrphanSweepPlanModel {
        OrphanSweepPlanModel(pathsToDelete: [], protectedCacheEntries: storageProtectedCacheExclusions())
    }

    public func storageUsageBreakdown(paths: StoragePathsModel) throws -> StorageBreakdownModel {
        StorageBreakdownModel()
    }

    public func storageProtectedCacheExclusions() -> [String] {
        ["com.apple.nsurlsessiond", "io.sentry", "sentry", "bayaan-car", "code_cache", "androidx.work"]
    }

    // MARK: - Adhkar

    public func adhkarCategories() -> [AdhkarCategory] { categories }

    public func dhikrItems(categoryId: String) -> [DhikrItem] { adhkarByCategory[categoryId] ?? [] }

    public func incrementAdhkarProgress(
        dhikrKey: String,
        time: LocalTimeContext,
        targetCount: UInt32,
        wrapAtTarget: Bool
    ) throws -> AdhkarDailyEntryModel {
        lock.withLock {
            let key = "\(time.localYmd):\(dhikrKey)"
            let prev = adhkarEntries[key]?.count ?? 0
            let next = (wrapAtTarget && targetCount > 0 && prev >= targetCount) ? 1 : prev + 1
            let entry = AdhkarDailyEntryModel(
                dhikrKey: dhikrKey,
                dateYmd: time.localYmd,
                count: next,
                targetCount: targetCount,
                completed: targetCount > 0 && next >= targetCount,
                updatedAtMs: time.nowUnixMs
            )
            adhkarEntries[key] = entry
            return entry
        }
    }

    public func getAdhkarDailySummary(time: LocalTimeContext) throws -> AdhkarDailySummaryModel {
        lock.withLock {
            let entries = adhkarEntries.values.filter { $0.dateYmd == time.localYmd }
            let taps = entries.reduce(UInt32(0)) { $0 + $1.count }
            let completed = UInt32(entries.filter(\.completed).count)
            return AdhkarDailySummaryModel(
                dateYmd: time.localYmd,
                todayTotalTaps: taps,
                todayCompletedItems: completed,
                currentStreakDays: taps > 0 ? 1 : 0,
                longestStreakDays: taps > 0 ? 1 : 0,
                lifetimeTotalTaps: UInt64(taps),
                activeDaysCount: taps > 0 ? 1 : 0,
                entries: Array(entries)
            )
        }
    }

    @discardableResult
    public func resetAllAdhkarForDate(_ dateYmd: String) throws -> UInt32 {
        lock.withLock {
            let matching = adhkarEntries.keys.filter { $0.hasPrefix("\(dateYmd):") }
            for k in matching { adhkarEntries.removeValue(forKey: k) }
            return UInt32(matching.count)
        }
    }

    public func getAdhkarTimeWindow(time: LocalTimeContext) throws -> AdhkarTimeWindowKind {
        (time.localHour >= 4 && time.localHour < 15) ? .morning : .evening
    }

    public func getSituationalAdhkarSuperCategory(time: LocalTimeContext) throws -> String? {
        if time.localHour >= 4 && time.localHour < 11 { return "morning-adhkar" }
        if time.localHour >= 17 && time.localHour < 21 { return "evening-adhkar" }
        if time.localHour >= 21 || time.localHour < 4 { return "before-sleep" }
        return nil
    }

    public func resolveAdhkarAudio(superId: String?, dhikrId: String) throws -> AdhkarAudioRefModel? { nil }

    @discardableResult
    public func toggleFavoriteDhikr(dhikrId: String, nowMs: Int64) throws -> Bool {
        lock.withLock {
            if favoriteAdhkar.contains(dhikrId) {
                favoriteAdhkar.remove(dhikrId)
                return false
            }
            favoriteAdhkar.insert(dhikrId)
            return true
        }
    }

    public func listFavoriteAdhkarIds() throws -> [String] {
        lock.withLock { Array(favoriteAdhkar) }
    }

    // MARK: - Audio Coordinator & Unified Audio

    public func audioDispatch(command: PlayerCommand) -> AudioTransition {
        lock.withLock {
            var effects: [AudioEffect] = []
            switch command {
            case let .loadQueue(source, tracks, startIndex, autoPlay):
                guard !tracks.isEmpty else { return snapshotLocked(effects: []) }
                let clampedIndex = min(Int(startIndex), tracks.count - 1)
                queues[source] = tracks
                indices[source] = clampedIndex
                let track = tracks[clampedIndex]
                if source == .ambient {
                    effects.append(autoPlay
                        ? .loadAndPlay(source: .ambient, track: track, startPositionMs: 0, playbackRate: 1.0)
                        : .loadPaused(source: .ambient, track: track, startPositionMs: 0, playbackRate: 1.0))
                    return snapshotLocked(effects: effects)
                }
                let shouldClaim = autoPlay || activeSource == nil || activeSource == source
                if shouldClaim {
                    if let prev = activeSource, prev != source, status == .playing {
                        effects.append(.pause(source: prev))
                    }
                    activeSource = source
                    positionMs = 0
                    status = autoPlay ? .playing : .paused
                }
                effects.append(autoPlay
                    ? .loadAndPlay(source: source, track: track, startPositionMs: 0, playbackRate: playbackRate)
                    : .loadPaused(source: source, track: track, startPositionMs: 0, playbackRate: playbackRate))
                if activeSource == source, let ls = lockScreenLocked() {
                    effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked()))
                }
            case .play:
                if let src = activeSource {
                    status = .playing
                    effects.append(.resume(source: src))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .pause:
                if let src = activeSource {
                    status = .paused
                    effects.append(.pause(source: src))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .togglePlayPause:
                if let src = activeSource {
                    if status == .playing { status = .paused; effects.append(.pause(source: src)) }
                    else { status = .playing; effects.append(.resume(source: src)) }
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case .stop:
                if let src = activeSource { effects.append(.stop(source: src)) }
                activeSource = nil; status = .idle; positionMs = 0
                effects.append(.clearLockScreen)
            case let .seekTo(ms):
                if let src = activeSource { positionMs = ms; effects.append(.seekToMs(source: src, positionMs: ms)) }
            case .skipNext:
                if let src = activeSource, let queue = queues[src], !queue.isEmpty {
                    let current = indices[src] ?? 0
                    if current + 1 < queue.count {
                        indices[src] = current + 1; positionMs = 0; status = .playing
                        effects.append(.loadAndPlay(source: src, track: queue[current + 1], startPositionMs: 0, playbackRate: playbackRate))
                        if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                    }
                }
            case .skipPrevious:
                if let src = activeSource, let queue = queues[src], !queue.isEmpty {
                    let current = indices[src] ?? 0
                    if current > 0 {
                        indices[src] = current - 1; positionMs = 0; status = .playing
                        effects.append(.loadAndPlay(source: src, track: queue[current - 1], startPositionMs: 0, playbackRate: playbackRate))
                        if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                    }
                }
            case let .setRate(rate):
                playbackRate = min(2.0, max(0.5, rate))
                if let src = activeSource {
                    effects.append(.setPlaybackRate(source: src, rate: playbackRate))
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case let .setRepeatMode(mode):
                repeatMode = mode
            case let .activateSource(source):
                if source != .ambient, let queue = queues[source], !queue.isEmpty {
                    if let prev = activeSource, prev != source, status == .playing { effects.append(.pause(source: prev)) }
                    activeSource = source
                    if let ls = lockScreenLocked() { effects.append(.updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())) }
                }
            case let .releaseSource(source):
                if activeSource == source {
                    effects.append(.stop(source: source))
                    activeSource = nil; status = .idle
                    effects.append(.clearLockScreen)
                }
            }
            return snapshotLocked(effects: effects)
        }
    }

    public func audioLoadQueue(source: AudioSourceKind, tracks: [AudioTrack], startIndex: UInt32, autoPlay: Bool) -> AudioTransition {
        audioDispatch(command: .loadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay))
    }

    public func audioState() -> PlaybackState {
        lock.withLock { playbackStateLocked() }
    }

    public func audioSyncPositionMs(source: AudioSourceKind, positionMs ms: UInt64) -> [AudioEffect] {
        lock.withLock {
            if activeSource == source { positionMs = ms }
            return []
        }
    }

    public func setMicActive(_ active: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            micActive = active
            var effects: [UnifiedAudioEffect] = []
            if active {
                if let src = activeSource, status == .playing {
                    status = .paused
                    effects.append(.coordinator(effect: .pause(source: src)))
                }
                effects.append(.pauseAllAmbient)
                effects.append(.configureAudioSession(mode: .micCapture))
            } else {
                effects.append(.configureAudioSession(mode: .playback))
            }
            return unifiedSnapshotLocked(effects: effects)
        }
    }

    public func audioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition {
        let tr = audioDispatch(command: command)
        return lock.withLock {
            unifiedSnapshotLocked(effects: tr.effects.map { .coordinator(effect: $0) })
        }
    }

    public func audioUnifiedLoadQueue(source: AudioSourceKind, tracks: [AudioTrack], startIndex: UInt32, autoPlay: Bool) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .loadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay))
    }

    public func audioUnifiedSnapshot() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func audioSetAmbient(soundId: AmbientSoundKind, volume: Float, enabled: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            unifiedSnapshotLocked(effects: [.setAmbientTrack(soundId: soundId, enabled: enabled, volume: volume)])
        }
    }

    public func audioStopAllAmbient() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.stopAllAmbient]) }
    }

    public func audioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        lock.withLock {
            switch mode {
            case nil:
                sleepTimer = nil
            case .endOfSurah:
                sleepTimer = SleepTimerStateModel(mode: .endOfSurah, remainingMs: nil)
            case let .minutes(minutes):
                let clamped = max(1, minutes)
                sleepTimer = SleepTimerStateModel(
                    mode: .minutes(clamped),
                    remainingMs: UInt64(clamped) * 60_000
                )
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func audioPlayWord(verseKey: VerseKey, position: UInt16, urlOverride: String?) throws -> UnifiedAudioTransition {
        let url = try urlOverride ?? buildWbwWordAudioUrl(surah: verseKey.surah, ayah: verseKey.ayah, position: position)
        return lock.withLock {
            unifiedSnapshotLocked(effects: [.playWord(verseKey: verseKey, position: position, url: url)])
        }
    }

    public func audioStopWord() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.stopWord]) }
    }

    public func mushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func mushafPlayerProvideTimestampsJson(rewayatId: String, surah: UInt16, json: String) throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: []) }
    }

    public func timestampsForSurah(rewayatId: String, surah: UInt16) throws -> [AyahTimingModel] {
        _ = rewayatId
        _ = surah
        return []
    }

    public func parseCdnTimestampsJson(surah: UInt16, json: String) throws -> [AyahTimingModel] {
        _ = surah
        _ = json
        return []
    }

    public func mushafPlayerPause() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .pausePlayer)]) }
    }

    public func mushafPlayerResume() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .resumePlayer)]) }
    }

    public func mushafPlayerStop() throws -> UnifiedAudioTransition {
        lock.withLock { unifiedSnapshotLocked(effects: [.mushafPlayer(effect: .stopPlayer)]) }
    }

    private func unifiedSnapshotLocked(effects: [UnifiedAudioEffect]) -> UnifiedAudioTransition {
        let channel: AudioChannelKind
        if micActive {
            channel = .micActive
        } else if let src = activeSource {
            switch src {
            case .main: channel = .main
            case .mushaf: channel = .mushaf
            case .adhkar: channel = .adhkar
            case .ambient: channel = .idle
            }
        } else {
            channel = .idle
        }
        return UnifiedAudioTransition(
            activeChannel: channel,
            playbackState: playbackStateLocked(),
            mushafState: .idle,
            adhkarSession: nil,
            wordState: nil,
            ambientMixer: AmbientMixerStateModel(pausedForMic: micActive),
            micActive: micActive,
            sessionMode: micActive ? .micCapture : (channel == .idle ? .inactive : .playback),
            lockScreen: lockScreenLocked(),
            capabilities: capabilitiesLocked(),
            sleepTimer: sleepTimer,
            carMode: carMode,
            adhkarTrackControls: nil,
            notices: [],
            effects: effects
        )
    }

    private func playbackStateLocked() -> PlaybackState {
        guard let src = activeSource, let queue = queues[src], !queue.isEmpty else { return .idle }
        let idx = min(indices[src] ?? 0, queue.count - 1)
        let track = queue[idx]
        return PlaybackState(
            activeSource: src,
            status: status,
            currentTrack: track,
            positionMs: positionMs,
            durationMs: track.durationMs ?? 120_000,
            playbackRate: playbackRate,
            repeatMode: repeatMode,
            queueIndex: UInt32(idx),
            queueLen: UInt32(queue.count)
        )
    }

    private func capabilitiesLocked() -> RemoteCapabilities {
        guard let src = activeSource, let queue = queues[src], !queue.isEmpty else { return RemoteCapabilities() }
        let idx = min(indices[src] ?? 0, queue.count - 1)
        return RemoteCapabilities(
            canPlay: status != .playing,
            canPause: status == .playing,
            canNext: idx + 1 < queue.count,
            canPrevious: idx > 0,
            canSeek: true,
            canStop: true
        )
    }

    private func lockScreenLocked() -> LockScreenMetadata? {
        guard let src = activeSource, src != .ambient else { return nil }
        let state = playbackStateLocked()
        guard let track = state.currentTrack else { return nil }
        return LockScreenMetadata(
            source: src, title: track.title, artist: track.artist, album: track.subtitle,
            artworkUrl: track.artworkUrl, durationMs: state.durationMs, positionMs: state.positionMs,
            isPlaying: state.status == .playing, playbackRate: state.playbackRate
        )
    }

    private func snapshotLocked(effects: [AudioEffect]) -> AudioTransition {
        AudioTransition(state: playbackStateLocked(), capabilities: capabilitiesLocked(), lockScreen: lockScreenLocked(), effects: effects)
    }

    // MARK: - User Data

    public func addBookmark(_ bookmark: Bookmark) { lock.withLock { bookmarks[bookmark.verseKey] = bookmark } }
    public func removeBookmark(verseKey: VerseKey) -> Bool { lock.withLock { bookmarks.removeValue(forKey: verseKey) != nil } }
    public func listBookmarks() -> [Bookmark] { lock.withLock { bookmarks.values.sorted { $0.createdAtMs > $1.createdAtMs } } }
    public func upsertNote(_ note: VerseNote) { lock.withLock { notes[note.verseKey] = note } }
    public func getNote(for verseKey: VerseKey) -> VerseNote? { lock.withLock { notes[verseKey] } }
    public func upsertHighlight(_ highlight: VerseHighlight) { lock.withLock { highlights[highlight.verseKey] = highlight } }
    public func highlights(forSurah surah: UInt16) -> [VerseHighlight] {
        lock.withLock { highlights.values.filter { $0.verseKey.surah == surah }.sorted { $0.verseKey.ayah < $1.verseKey.ayah } }
    }
    @discardableResult
    public func deleteHighlight(id: String) throws -> Bool {
        lock.withLock {
            guard let key = highlights.first(where: { $0.value.id == id })?.key else { return false }
            highlights.removeValue(forKey: key)
            return true
        }
    }
    @discardableResult
    public func deleteHighlightsForVerse(verseKey: VerseKey) throws -> UInt32 {
        lock.withLock { highlights.removeValue(forKey: verseKey) != nil ? 1 : 0 }
    }

    public func getAppSettings() throws -> AppSettingsSnapshotModel { lock.withLock { settings } }

    @discardableResult
    public func updateAppSettings(_ patch: AppSettingsPatchModel) throws -> AppSettingsSnapshotModel {
        lock.withLock {
            settings = AppSettingsSnapshotModel(
                language: patch.language ?? settings.language,
                readingThemeId: patch.readingThemeId ?? settings.readingThemeId,
                darkReadingThemeId: patch.darkReadingThemeId ?? settings.darkReadingThemeId,
                mushafScript: patch.mushafScript ?? settings.mushafScript,
                rewayah: patch.rewayah ?? settings.rewayah,
                tajweedEnabled: patch.tajweedEnabled ?? settings.tajweedEnabled,
                rewayahHighlightsEnabled: patch.rewayahHighlightsEnabled ?? settings.rewayahHighlightsEnabled,
                allahNameHighlightColor: patch.setAllahNameHighlight ? (patch.allahNameHighlightColor ?? .none) : settings.allahNameHighlightColor,
                keepScreenAwake: patch.keepScreenAwake ?? settings.keepScreenAwake,
                arabicFontScale: patch.arabicFontScale ?? settings.arabicFontScale,
                translationFontScale: patch.translationFontScale ?? settings.translationFontScale,
                activeTranslationIds: patch.activeTranslationIds ?? settings.activeTranslationIds,
                activeTafseerId: patch.setActiveTafseer ? patch.activeTafseerId : settings.activeTafseerId,
                defaultReciterId: patch.setDefaultReciter ? patch.defaultReciterId : settings.defaultReciterId,
                defaultRewayatId: patch.setDefaultReciter ? patch.defaultRewayatId : settings.defaultRewayatId,
                playbackSpeed: patch.playbackSpeed ?? settings.playbackSpeed,
                recitationHideText: patch.recitationHideText ?? settings.recitationHideText,
                recitationCheckMistakes: patch.recitationCheckMistakes ?? settings.recitationCheckMistakes,
                recitationCheckTashkeel: patch.recitationCheckTashkeel ?? settings.recitationCheckTashkeel,
                recitationCheckTajweed: patch.recitationCheckTajweed ?? settings.recitationCheckTajweed,
                recitationMistakeHaptics: patch.recitationMistakeHaptics ?? settings.recitationMistakeHaptics,
                hapticsEnabled: patch.hapticsEnabled ?? settings.hapticsEnabled,
                analyticsConsent: patch.analyticsConsent ?? settings.analyticsConsent,
                updatedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
                appearanceMode: patch.appearanceMode ?? settings.appearanceMode,
                pageDesign: patch.pageDesign ?? settings.pageDesign,
                arabicTextWeight: patch.arabicTextWeight ?? settings.arabicTextWeight,
                showThemes: patch.showThemes ?? settings.showThemes,
                showWbw: patch.showWbw ?? settings.showWbw,
                viewMode: patch.viewMode ?? settings.viewMode,
                scrollDirection: patch.scrollDirection ?? settings.scrollDirection,
                lastScreenWasMushaf: patch.lastScreenWasMushaf ?? settings.lastScreenWasMushaf
            )
            if let lang = patch.language { activeLanguage = lang }
            return settings
        }
    }

    public func defaultReadingAidsForLanguage(_ language: LanguageCode) -> ReadingAidsSettingsModel {
        let showEnAids = language != .ar
        return ReadingAidsSettingsModel(
            showTranslation: showEnAids,
            showTransliteration: false,
            wbwShowTranslation: showEnAids,
            wbwShowTransliteration: false
        )
    }

    public func getReadingAidsForLanguage(_ language: LanguageCode) throws -> ReadingAidsSettingsModel {
        lock.withLock {
            let defaults = defaultReadingAidsForLanguage(language)
            let prefix = "readingAids:\(language.rawValue):"
            return ReadingAidsSettingsModel(
                showTranslation: preferences["\(prefix)showTranslation"].map { $0 == "1" } ?? defaults.showTranslation,
                showTransliteration: preferences["\(prefix)showTransliteration"].map { $0 == "1" } ?? defaults.showTransliteration,
                wbwShowTranslation: preferences["\(prefix)wbwShowTranslation"].map { $0 == "1" } ?? defaults.wbwShowTranslation,
                wbwShowTransliteration: preferences["\(prefix)wbwShowTransliteration"].map { $0 == "1" } ?? defaults.wbwShowTransliteration
            )
        }
    }

    @discardableResult
    public func updateReadingAidsForLanguage(
        _ language: LanguageCode,
        patch: ReadingAidsPatchModel
    ) throws -> ReadingAidsSettingsModel {
        lock.withLock {
            let prefix = "readingAids:\(language.rawValue):"
            if let v = patch.showTranslation { preferences["\(prefix)showTranslation"] = v ? "1" : "0" }
            if let v = patch.showTransliteration { preferences["\(prefix)showTransliteration"] = v ? "1" : "0" }
            if let v = patch.wbwShowTranslation { preferences["\(prefix)wbwShowTranslation"] = v ? "1" : "0" }
            if let v = patch.wbwShowTransliteration { preferences["\(prefix)wbwShowTransliteration"] = v ? "1" : "0" }
        }
        return try getReadingAidsForLanguage(language)
    }

    public func getMushafSessionState() throws -> MushafSessionStateModel? { lock.withLock { mushafSession } }
    public func saveMushafSessionState(_ state: MushafSessionStateModel) throws { lock.withLock { mushafSession = state } }
    public func getPreference(key: String) throws -> String? { lock.withLock { preferences[key] } }
    public func setPreference(key: String, value: String, updatedAtMs: Int64) throws { lock.withLock { preferences[key] = value } }
    @discardableResult
    public func deletePreference(key: String) throws -> Bool { lock.withLock { preferences.removeValue(forKey: key) != nil } }
    public func whatsNewShouldShow(currentVersion: String) throws -> Bool { lock.withLock { lastSeenVersion != currentVersion } }
    public func whatsNewMarkSeen(version: String) throws { lock.withLock { lastSeenVersion = version } }

    public func listPlaylists() throws -> [UserPlaylistRecord] { lock.withLock { playlists } }
    public func createPlaylist(_ playlist: UserPlaylistRecord) throws { lock.withLock { playlists.insert(playlist, at: 0) } }
    @discardableResult
    public func updatePlaylist(id: String, name: String, description: String?, color: String, updatedAtMs: Int64) throws -> Bool {
        lock.withLock {
            guard let idx = playlists.firstIndex(where: { $0.id == id }) else { return false }
            playlists[idx].name = name
            playlists[idx].description = description
            playlists[idx].color = color
            playlists[idx].updatedAtMs = updatedAtMs
            return true
        }
    }
    @discardableResult
    public func deletePlaylist(id: String) throws -> Bool {
        lock.withLock {
            let before = playlists.count
            playlists.removeAll { $0.id == id }
            playlistTracks.removeValue(forKey: id)
            return playlists.count != before
        }
    }
    public func listPlaylistTracks(playlistId: String) throws -> [PlaylistTrackRecord] {
        lock.withLock { playlistTracks[playlistId] ?? [] }
    }
    public func addPlaylistTrack(_ track: PlaylistTrackRecord) throws {
        lock.withLock {
            playlistTracks[track.playlistId, default: []].append(track)
            if let idx = playlists.firstIndex(where: { $0.id == track.playlistId }) {
                playlists[idx].itemCount = UInt32(playlistTracks[track.playlistId]?.count ?? 0)
            }
        }
    }
    @discardableResult
    public func removePlaylistItem(itemId: String) throws -> Bool {
        lock.withLock {
            for pid in playlistTracks.keys {
                if let idx = playlistTracks[pid]?.firstIndex(where: { $0.id == itemId }) {
                    playlistTracks[pid]?.remove(at: idx)
                    return true
                }
            }
            return false
        }
    }
    public func reorderPlaylistItems(playlistId: String, orderedItemIds: [String], updatedAtMs: Int64) throws {
        lock.withLock {
            let current = playlistTracks[playlistId] ?? []
            let byId = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
            playlistTracks[playlistId] = orderedItemIds.compactMap { byId[$0] }
        }
    }

    public func listFavoriteReciters() throws -> [FavoriteReciterRecord] { lock.withLock { favoriteReciters } }
    @discardableResult
    public func toggleFavoriteReciter(reciterId: String, rewayatId: String?, nowMs: Int64) throws -> Bool {
        lock.withLock {
            if let idx = favoriteReciters.firstIndex(where: { $0.reciterId == reciterId }) {
                favoriteReciters.remove(at: idx)
                return false
            }
            favoriteReciters.append(FavoriteReciterRecord(reciterId: reciterId, rewayatId: rewayatId, createdAtMs: nowMs))
            return true
        }
    }

    public func listFavoriteSurahs() throws -> [FavoriteSurahRecord] { lock.withLock { favoriteSurahs } }
    @discardableResult
    public func toggleFavoriteSurah(
        surahNumber: UInt16,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Int64
    ) throws -> Bool {
        lock.withLock {
            if let idx = favoriteSurahs.firstIndex(where: { $0.surahNumber == surahNumber && $0.reciterId == reciterId && $0.rewayatId == rewayatId }) {
                favoriteSurahs.remove(at: idx)
                return false
            }
            let id = "\(reciterId ?? "none")-\(surahNumber)-\(rewayatId ?? "hafs")"
            favoriteSurahs.insert(
                FavoriteSurahRecord(
                    id: id, surahNumber: surahNumber, reciterId: reciterId,
                    rewayatId: rewayatId, userRecitationId: userRecitationId, createdAtMs: nowMs
                ),
                at: 0
            )
            return true
        }
    }

    public func listListeningHistory(limit: UInt32) throws -> [ListeningHistoryRecord] {
        lock.withLock { Array(listeningHistory.prefix(Int(limit))) }
    }
    public func recordListeningHistory(_ entry: ListeningHistoryRecord, incrementPlays: Bool) throws {
        lock.withLock {
            listeningHistory.removeAll { $0.id == entry.id }
            listeningHistory.insert(entry, at: 0)
        }
    }
    @discardableResult
    public func clearListeningHistory() throws -> UInt32 {
        lock.withLock {
            let count = UInt32(listeningHistory.count)
            listeningHistory.removeAll()
            return count
        }
    }

    public func listUserUploads() throws -> [UserUploadRecord] { lock.withLock { uploads } }
    public func upsertUserUpload(_ upload: UserUploadRecord) throws {
        lock.withLock {
            if let idx = uploads.firstIndex(where: { $0.id == upload.id }) {
                uploads[idx] = upload
            } else {
                uploads.insert(upload, at: 0)
            }
        }
    }
    @discardableResult
    public func deleteUserUpload(id: String) throws -> Bool {
        lock.withLock {
            let before = uploads.count
            uploads.removeAll { $0.id == id }
            return uploads.count != before
        }
    }

    public func searchHistoryList(scope: String) throws -> [String] { lock.withLock { searchHistory[scope] ?? [] } }
    @discardableResult
    public func searchHistoryPush(scope: String, query: String) throws -> [String] {
        lock.withLock {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return searchHistory[scope] ?? [] }
            var list = searchHistory[scope] ?? []
            list.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
            list.insert(trimmed, at: 0)
            if list.count > 25 { list = Array(list.prefix(25)) }
            searchHistory[scope] = list
            return list
        }
    }
    public func searchHistoryClear(scope: String) throws { lock.withLock { searchHistory[scope] = [] } }

    // MARK: - Localization

    public func setLanguage(_ language: LanguageCode) { lock.withLock { activeLanguage = language } }
    public func currentLanguage() -> LanguageCode { lock.withLock { activeLanguage } }

    public func translate(_ key: String) -> String {
        let lang = currentLanguage()
        let table: [String: [LanguageCode: String]] = [
            "nav.home": [.en: "Home", .ar: "الرئيسية", .ur: "ہوم", .fr: "Accueil", .id: "Beranda"],
            "nav.surahs": [.en: "Surahs", .ar: "السور", .ur: "سورتیں", .fr: "Sourates", .id: "Surah"],
            "nav.search": [.en: "Search", .ar: "بحث", .ur: "تلاش", .fr: "Recherche", .id: "Cari"],
            "nav.adhkar": [.en: "Adhkar", .ar: "الأذكار", .ur: "اذکار", .fr: "Adhkar", .id: "Dzikir"],
            "nav.settings": [.en: "Settings", .ar: "الإعدادات", .ur: "ترتیبات", .fr: "Paramètres", .id: "Pengaturan"],
            "mushaf.title": [.en: "Mushaf", .ar: "المصحف", .ur: "مصحف", .fr: "Mushaf", .id: "Mushaf"],
        ]
        return table[key]?[lang] ?? table[key]?[.en] ?? key
    }

    public func translateWith(key: String, params: [TranslationParam]) -> String {
        var result = translate(key)
        for p in params { result = result.replacingOccurrences(of: "{{\(p.key)}}", with: p.value) }
        return result
    }

    public func translatePlural(key: String, count: Int64, params: [TranslationParam]) -> String {
        translateWith(key: key, params: params + [TranslationParam(key: "count", value: formatNumber(count))])
    }

    public func formatNumber(_ value: Int64) -> String {
        let lang = currentLanguage()
        let formatted = NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
        switch lang {
        case .ar: return convertAsciiDigits(formatted, zeroScalar: 0x0660)
        case .fa: return convertAsciiDigits(formatted, zeroScalar: 0x06F0)
        case .bn: return convertAsciiDigits(formatted, zeroScalar: 0x09E6)
        case .hi: return convertAsciiDigits(formatted, zeroScalar: 0x0966)
        default: return formatted
        }
    }

    public func supportedLanguages() -> [LanguageCode] { LanguageCode.allCases }

    public func languageConfigs() -> [LanguageConfigModel] {
        LanguageCode.allCases.map { code in
            LanguageConfigModel(
                code: code,
                bcp47: code.rawValue,
                endonym: code.endonym,
                englishName: code.rawValue.uppercased(),
                direction: code.direction,
                script: code.isRTL ? .arab : .latn,
                uiFont: code.isRTL ? .plexSansArabic : .manrope,
                allowsLetterSpacing: !code.isRTL,
                scriptNameIsArabic: code == .ar,
                understandsArabic: code == .ar,
                recommendedTranslationId: code == .ar ? nil : "saheeh",
                recommendedTafseerId: code == .ar ? "16" : "169"
            )
        }
    }

    public func recommendedContent(for language: LanguageCode) throws -> RecommendedContentModel {
        RecommendedContentModel(
            language: language,
            translationId: language == .ar ? nil : "saheeh",
            tafseerId: language == .ar ? "16" : "169",
            needsTranslation: language != .ar,
            defaultActiveTranslations: language == .ar ? [] : ["saheeh"],
            defaultActiveTafseer: language == .ar ? "16" : "169"
        )
    }

    // MARK: - Helpers & Sample Data

    private func convertAsciiDigits(_ text: String, zeroScalar: UInt32) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x30 && scalar.value <= 0x39,
               let mapped = UnicodeScalar(zeroScalar + (scalar.value - 0x30)) {
                result.unicodeScalars.append(mapped)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private func foldArabicDigits(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            if scalar.value >= 0x0660 && scalar.value <= 0x0669,
               let mapped = UnicodeScalar(0x30 + (scalar.value - 0x0660)) {
                result.unicodeScalars.append(mapped)
            } else if scalar.value >= 0x06F0 && scalar.value <= 0x06F9,
                      let mapped = UnicodeScalar(0x30 + (scalar.value - 0x06F0)) {
                result.unicodeScalars.append(mapped)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private static func buildSamplePage(script: MushafScript, rewayah: RewayahId, pageNumber: UInt16) -> PageLayout {
        if pageNumber == 1 {
            let fatihaVerses: [(UInt16, [String])] = [
                (1, ["بِسْمِ", "ٱللَّهِ", "ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ", "۝١"]),
                (2, ["ٱلْحَمْدُ", "لِلَّهِ", "رَبِّ", "ٱلْعَـٰلَمِينَ", "۝٢"]),
                (3, ["ٱلرَّحْمَـٰنِ", "ٱلرَّحِيمِ", "۝٣"]),
                (4, ["مَـٰلِكِ", "يَوْمِ", "ٱلدِّينِ", "۝٤"]),
                (5, ["إِيَّاكَ", "نَعْبُدُ", "وَإِيَّاكَ", "نَسْتَعِينُ", "۝٥"]),
                (6, ["ٱهْدِنَا", "ٱلصِّرَٰطَ", "ٱلْمُسْتَقِيمَ", "۝٦"]),
                (7, ["صِرَٰطَ", "ٱلَّذِينَ", "أَنْعَمْتَ", "عَلَيْهِمْ", "غَيْرِ", "ٱلْمَغْضُوبِ", "عَلَيْهِمْ", "وَلَا", "ٱلضَّآلِّينَ", "۝٧"]),
            ]
            var wordId: UInt32 = 1
            var lines: [MushafLine] = [MushafLine(lineNumber: 1, lineType: .surahName, isCentered: true, surahNumber: 1)]
            for (idx, entry) in fatihaVerses.enumerated() {
                let vk = VerseKey(surah: 1, ayah: entry.0)
                let words = entry.1.enumerated().map { pos, token -> MushafWord in
                    defer { wordId += 1 }
                    return MushafWord(id: wordId, verseKey: vk, position: UInt16(pos + 1), text: token, isAyahEnd: pos == entry.1.count - 1)
                }
                lines.append(MushafLine(lineNumber: UInt8(idx + 2), lineType: .ayah, isCentered: true, words: words))
            }
            return PageLayout(pageNumber: 1, script: script, rewayah: rewayah, juzNumber: 1, hizbNumber: 1, lines: lines)
        }
        let surahId: UInt16 = pageNumber == 42 ? 2 : (pageNumber == 604 ? 112 : min(114, max(2, pageNumber / 5)))
        let ayahBase: UInt16 = pageNumber == 42 ? 255 : 1
        let sampleTokens = ["ٱللَّهُ", "لَآ", "إِلَـٰهَ", "إِلَّا", "هُوَ", "ٱلْحَىُّ", "ٱلْقَيُّومُ", "۝"]
        var lines: [MushafLine] = []
        var wordId: UInt32 = UInt32(pageNumber) * 200
        for lineNo in UInt8(1)...UInt8(15) {
            let ayah = min(QuranCatalog.verseCount(forSurah: surahId), ayahBase + UInt16(lineNo - 1) / 3)
            let vk = VerseKey(surah: surahId, ayah: max(1, ayah))
            let words = sampleTokens.enumerated().map { idx, token -> MushafWord in
                defer { wordId += 1 }
                return MushafWord(id: wordId, verseKey: vk, position: UInt16(idx + 1), text: token, isAyahEnd: idx == sampleTokens.count - 1)
            }
            lines.append(MushafLine(lineNumber: lineNo, lineType: .ayah, isCentered: false, words: words))
        }
        let juz = UInt8(min(30, max(1, Int(pageNumber - 1) / 20 + 1)))
        let hizb = UInt8(min(60, max(1, Int(juz) * 2 - 1)))
        return PageLayout(pageNumber: pageNumber, script: script, rewayah: rewayah, juzNumber: juz, hizbNumber: hizb, lines: lines)
    }

    private static func buildCanonicalSurahs() -> [SurahMeta] {
        let names: [(String, String, String, RevelationPlace, UInt16)] = [
            ("Al-Fatihah", "الفاتحة", "The Opener", .makkah, 1),
            ("Al-Baqarah", "البقرة", "The Cow", .madinah, 2),
            ("Ali 'Imran", "آل عمران", "Family of Imran", .madinah, 50),
            ("An-Nisa", "النساء", "The Women", .madinah, 77),
            ("Al-Ma'idah", "المائدة", "The Table Spread", .madinah, 106),
            ("Al-An'am", "الأنعام", "The Cattle", .makkah, 128),
            ("Al-A'raf", "الأعراف", "The Heights", .makkah, 151),
            ("Al-Anfal", "الأنفال", "The Spoils of War", .madinah, 177),
            ("At-Tawbah", "التوبة", "The Repentance", .madinah, 187),
            ("Yunus", "يونس", "Jonah", .makkah, 208),
            ("Hud", "هود", "Hud", .makkah, 221),
            ("Yusuf", "يوسف", "Joseph", .makkah, 235),
            ("Ar-Ra'd", "الرعد", "The Thunder", .madinah, 249),
            ("Ibrahim", "إبراهيم", "Abraham", .makkah, 255),
            ("Al-Hijr", "الحجر", "The Rocky Tract", .makkah, 262),
            ("An-Nahl", "النحل", "The Bee", .makkah, 267),
            ("Al-Isra", "الإسراء", "The Night Journey", .makkah, 282),
            ("Al-Kahf", "الكهف", "The Cave", .makkah, 293),
            ("Maryam", "مريم", "Mary", .makkah, 305),
            ("Taha", "طه", "Ta-Ha", .makkah, 312),
        ]
        return (1...114).map { idx in
            let id = UInt16(idx)
            let count = QuranCatalog.verseCount(forSurah: id)
            if idx <= names.count {
                let info = names[idx - 1]
                let endPage: UInt16 = idx < names.count ? max(info.4, names[idx].4 - 1) : 321
                let juz = UInt8(min(30, max(1, Int(info.4 - 1) / 20 + 1)))
                return SurahMeta(id: id, name: info.0, nameArabic: info.1, translatedNameEnglish: info.2, revelationPlace: info.3, versesCount: count, startPage: info.4, endPage: endPage, juzStart: juz)
            }
            let specialNames: [Int: (String, String, String, UInt16)] = [
                36: ("Ya-Sin", "يس", "Ya Sin", 440),
                55: ("Ar-Rahman", "الرحمن", "The Beneficent", 531),
                56: ("Al-Waqi'ah", "الواقعة", "The Inevitable", 534),
                67: ("Al-Mulk", "الملك", "The Sovereignty", 562),
                112: ("Al-Ikhlas", "الإخلاص", "The Sincerity", 604),
                113: ("Al-Falaq", "الفلق", "The Daybreak", 604),
                114: ("An-Nas", "الناس", "Mankind", 604),
            ]
            if let sp = specialNames[idx] {
                let juz = UInt8(min(30, max(1, Int(sp.3 - 1) / 20 + 1)))
                return SurahMeta(id: id, name: sp.0, nameArabic: sp.1, translatedNameEnglish: sp.2, revelationPlace: .makkah, versesCount: count, startPage: sp.3, endPage: sp.3, juzStart: juz)
            }
            let estPage = UInt16(min(604, 322 + (idx - 21) * 3))
            let juz = UInt8(min(30, max(1, Int(estPage - 1) / 20 + 1)))
            return SurahMeta(id: id, name: "Surah \(idx)", nameArabic: "سورة \(idx)", translatedNameEnglish: "Chapter \(idx)", revelationPlace: .makkah, versesCount: count, startPage: estPage, endPage: estPage, juzStart: juz)
        }
    }

    private static func buildAdhkarCategories() -> [AdhkarCategory] {
        [
            AdhkarCategory(id: "morning-adhkar", title: "Morning Adhkar", subtitle: "أذكار الصباح", dhikrCount: 1),
            AdhkarCategory(id: "evening-adhkar", title: "Evening Adhkar", subtitle: "أذكار المساء", dhikrCount: 1),
        ]
    }

    private static func buildAdhkarItems() -> [String: [DhikrItem]] {
        [
            "morning-adhkar": [
                DhikrItem(id: "m1", categoryId: "morning-adhkar", arabic: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ", translation: "Glory is to Allah and praise is to Him.", transliteration: "SubhanAllahi wa bihamdihi.", repeatCount: 3, audioUrl: nil),
            ],
            "evening-adhkar": [
                DhikrItem(id: "e1", categoryId: "evening-adhkar", arabic: "أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ", translation: "We have reached the evening and unto Allah belongs all sovereignty.", transliteration: "Amsayna wa amsal-mulku lillah.", repeatCount: 1, audioUrl: nil),
            ],
        ]
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

extension PreviewBayaanEngine {
    public func m4SetMicActive(_ active: Bool) throws -> UnifiedAudioTransition {
        try setMicActive(active)
    }

    public func m4AudioUnifiedSnapshot() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedDispatch(command: PlayerCommand) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: command)
    }

    public func m4AudioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: [AudioTrack],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        lock.withLock {
            shuffledSources.remove(source)
            unshuffledQueues.removeValue(forKey: source)
        }
        return try audioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: startIndex, autoPlay: autoPlay)
    }

    public func m4AudioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: [AdhkarItemSpecModel],
        startIndex: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        try audioUnifiedLoadQueue(
            source: .adhkar,
            tracks: items.map(\.track),
            startIndex: startIndex,
            autoPlay: autoPlay
        )
    }

    public func m4AudioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs ms: UInt64
    ) throws -> UnifiedAudioTransition {
        _ = audioSyncPositionMs(source: source, positionMs: ms)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: UInt64
    ) throws -> UnifiedAudioTransition {
        _ = (source, durationMs)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnTrackEnded(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        let modeAndTimer: (RepeatMode, SleepTimerModeModel?) = lock.withLock {
            (repeatMode, sleepTimer?.mode)
        }
        if modeAndTimer.1 == .endOfSurah {
            _ = try audioSetSleepTimer(mode: nil)
            let paused = try audioUnifiedDispatch(command: .pause)
            return UnifiedAudioTransition(
                activeChannel: paused.activeChannel,
                playbackState: paused.playbackState,
                mushafState: paused.mushafState,
                adhkarSession: paused.adhkarSession,
                wordState: paused.wordState,
                ambientMixer: paused.ambientMixer,
                micActive: paused.micActive,
                sessionMode: paused.sessionMode,
                lockScreen: paused.lockScreen,
                capabilities: paused.capabilities,
                sleepTimer: nil,
                carMode: paused.carMode,
                adhkarTrackControls: paused.adhkarTrackControls,
                notices: paused.notices,
                effects: paused.effects + [.pauseAllAmbient]
            )
        }
        if modeAndTimer.0 == .one {
            _ = try audioUnifiedDispatch(command: .seekTo(positionMs: 0))
            return try audioUnifiedDispatch(command: .play)
        }
        let snap = try m4AudioQueueSnapshot(source: source)
        if Int(snap.currentIndex) + 1 < snap.tracks.count {
            return try audioUnifiedDispatch(command: .skipNext)
        }
        if modeAndTimer.0 == .all && !snap.tracks.isEmpty {
            return try m4AudioQueueJumpTo(source: source, index: 0, autoPlay: true)
        }
        return try audioUnifiedDispatch(command: .pause)
    }

    public func m4AudioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String
    ) throws -> UnifiedAudioTransition {
        let base = try audioUnifiedSnapshot()
        let notice = AudioNoticeModel(
            kind: .playbackFailure,
            preset: .error,
            title: "Couldn't play this recitation",
            message: errorMessage,
            dedupeKey: "playback-failure|\(source.rawValue)"
        )
        return UnifiedAudioTransition(
            activeChannel: base.activeChannel,
            playbackState: base.playbackState,
            mushafState: base.mushafState,
            adhkarSession: base.adhkarSession,
            wordState: base.wordState,
            ambientMixer: base.ambientMixer,
            micActive: base.micActive,
            sessionMode: base.sessionMode,
            lockScreen: base.lockScreen,
            capabilities: base.capabilities,
            sleepTimer: base.sleepTimer,
            carMode: base.carMode,
            adhkarTrackControls: base.adhkarTrackControls,
            notices: [notice],
            effects: base.effects
        )
    }

    public func m4AudioSetAmbient(
        soundId: AmbientSoundKind,
        volume: Float,
        enabled: Bool
    ) throws -> UnifiedAudioTransition {
        try audioSetAmbient(soundId: soundId, volume: volume, enabled: enabled)
    }

    public func m4AudioStopAllAmbient() throws -> UnifiedAudioTransition {
        try audioStopAllAmbient()
    }

    public func m4AudioSetSleepTimer(mode: SleepTimerModeModel?) throws -> UnifiedAudioTransition {
        try audioSetSleepTimer(mode: mode)
    }

    public func m4AudioOnSleepTimerTick(elapsedMs: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard let timer = sleepTimer, case let .minutes(mins) = timer.mode, let rem = timer.remainingMs else {
                return unifiedSnapshotLocked(effects: [])
            }
            if rem <= elapsedMs {
                sleepTimer = nil
                var fx: [UnifiedAudioEffect] = []
                if let src = activeSource, status == .playing || status == .loading || status == .buffering {
                    status = .paused
                    fx.append(.coordinator(effect: .pause(source: src)))
                    if let ls = lockScreenLocked() {
                        fx.append(.coordinator(effect: .updateLockScreen(metadata: ls, capabilities: capabilitiesLocked())))
                    }
                }
                fx.append(.pauseAllAmbient)
                return unifiedSnapshotLocked(effects: fx)
            }
            sleepTimer = SleepTimerStateModel(mode: .minutes(mins), remainingMs: rem - elapsedMs)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioOnWordEnded() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4AudioQueueSnapshot(source: AudioSourceKind) throws -> AudioQueueSnapshotModel {
        lock.withLock {
            let list = queues[source] ?? []
            let idx = min(indices[source] ?? 0, max(0, list.count - 1))
            return AudioQueueSnapshotModel(
                tracks: list,
                currentIndex: UInt32(idx),
                shuffled: shuffledSources.contains(source),
                repeatMode: repeatMode
            )
        }
    }

    public func m4AudioQueuePlayNext(source: AudioSourceKind, track: AudioTrack) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            if list.isEmpty {
                list = [track]
                indices[source] = 0
            } else {
                let idx = min(indices[source] ?? 0, list.count - 1)
                list.insert(track, at: idx + 1)
            }
            queues[source] = list
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueAdd(source: AudioSourceKind, tracks: [AudioTrack]) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            list.append(contentsOf: tracks)
            queues[source] = list
            if indices[source] == nil && !list.isEmpty {
                indices[source] = 0
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueRemove(source: AudioSourceKind, index: UInt32) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            let idx = Int(index)
            guard list.indices.contains(idx) else { return unifiedSnapshotLocked(effects: []) }
            let cur = indices[source] ?? 0
            list.remove(at: idx)
            queues[source] = list
            if list.isEmpty {
                indices[source] = 0
                if activeSource == source {
                    activeSource = nil
                    status = .idle
                    return unifiedSnapshotLocked(effects: [
                        .coordinator(effect: .stop(source: source)),
                        .coordinator(effect: .clearLockScreen),
                    ])
                }
                return unifiedSnapshotLocked(effects: [])
            }
            if idx < cur {
                indices[source] = cur - 1
            } else if idx == cur {
                indices[source] = min(cur, list.count - 1)
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueReorder(
        source: AudioSourceKind,
        fromIndex: UInt32,
        toIndex: UInt32
    ) throws -> UnifiedAudioTransition {
        lock.withLock {
            var list = queues[source] ?? []
            let from = Int(fromIndex)
            let to = Int(toIndex)
            guard list.indices.contains(from), list.indices.contains(to) else {
                return unifiedSnapshotLocked(effects: [])
            }
            let cur = indices[source] ?? 0
            let moved = list.remove(at: from)
            list.insert(moved, at: to)
            queues[source] = list
            if cur == from {
                indices[source] = to
            } else if from < cur && cur <= to {
                indices[source] = cur - 1
            } else if to <= cur && cur < from {
                indices[source] = cur + 1
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueJumpTo(
        source: AudioSourceKind,
        index: UInt32,
        autoPlay: Bool
    ) throws -> UnifiedAudioTransition {
        let tracks = lock.withLock { queues[source] ?? [] }
        return try audioUnifiedLoadQueue(source: source, tracks: tracks, startIndex: index, autoPlay: autoPlay)
    }

    public func m4AudioQueueClear(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            queues[source] = []
            indices[source] = 0
            shuffledSources.remove(source)
            unshuffledQueues.removeValue(forKey: source)
            if activeSource == source {
                activeSource = nil
                status = .idle
                return unifiedSnapshotLocked(effects: [
                    .coordinator(effect: .stop(source: source)),
                    .coordinator(effect: .clearLockScreen),
                ])
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueClearUpNext(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], !list.isEmpty else {
                return unifiedSnapshotLocked(effects: [])
            }
            let cur = min(indices[source] ?? 0, list.count - 1)
            if cur + 1 < list.count {
                list.removeSubrange((cur + 1)...)
                queues[source] = list
            }
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueShuffle(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], list.count > 1 else { return unifiedSnapshotLocked(effects: []) }
            if !shuffledSources.contains(source) {
                unshuffledQueues[source] = list
            }
            let cur = min(indices[source] ?? 0, list.count - 1)
            let current = list.remove(at: cur)
            var state = seed == 0 ? 1 : seed
            for i in stride(from: list.count - 1, through: 1, by: -1) {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let j = Int(state % UInt64(i + 1))
                list.swapAt(i, j)
            }
            list.insert(current, at: 0)
            queues[source] = list
            indices[source] = 0
            shuffledSources.insert(source)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueUnshuffle(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard let original = unshuffledQueues.removeValue(forKey: source) else {
                return unifiedSnapshotLocked(effects: [])
            }
            let curId = (queues[source] ?? []).indices.contains(indices[source] ?? 0)
                ? queues[source]?[indices[source] ?? 0].id
                : nil
            queues[source] = original
            indices[source] = curId.flatMap { id in original.firstIndex(where: { $0.id == id }) } ?? 0
            shuffledSources.remove(source)
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioQueueShuffleUpNext(source: AudioSourceKind, seed: UInt64) throws -> UnifiedAudioTransition {
        lock.withLock {
            guard var list = queues[source], list.count > 2 else { return unifiedSnapshotLocked(effects: []) }
            let cur = min(indices[source] ?? 0, list.count - 1)
            let start = cur + 1
            guard start + 1 < list.count else { return unifiedSnapshotLocked(effects: []) }
            var state = seed == 0 ? 1 : seed
            for i in stride(from: list.count - 1, through: start + 1, by: -1) {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let span = i - start + 1
                let j = start + Int(state % UInt64(span))
                list.swapAt(i, j)
            }
            queues[source] = list
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioCycleRepeatMode() throws -> UnifiedAudioTransition {
        let next: RepeatMode = lock.withLock {
            switch repeatMode {
            case .off: return .all
            case .all: return .one
            case .one, .ayahRange: return .off
            }
        }
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: next))
    }

    public func m4AudioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: UInt32
    ) throws -> UnifiedAudioTransition {
        _ = (source, start, end, remainingRepeats)
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: .ayahRange))
    }

    public func m4AudioRepeatStudioStart(_ request: RepeatStudioRequestModel) throws -> UnifiedAudioTransition {
        _ = request
        return try audioUnifiedDispatch(command: .setRepeatMode(mode: .ayahRange))
    }

    public func m4AudioRepeatStudioSetTimings(
        surah: UInt16,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: [RawAyahTimingModel]
    ) throws -> RepeatStudioSnapshotModel {
        RepeatStudioSnapshotModel(active: false, surah: surah)
    }

    public func m4AudioRepeatStudioStop() throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .setRepeatMode(mode: .off))
    }

    public func m4AudioRepeatStudioSnapshot() throws -> RepeatStudioSnapshotModel {
        RepeatStudioSnapshotModel()
    }

    public func m4AudioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: UInt64,
        nowMs: UInt64?,
        enforceSeekSettle: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (nowMs, enforceSeekSettle)
        return try audioUnifiedSyncPositionMs(source: source, positionMs: positionMs)
    }

    public func m4MushafPlayerStart(_ request: MushafPlaybackRequestModel) throws -> UnifiedAudioTransition {
        try mushafPlayerStart(request)
    }

    public func m4MushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: UInt16,
        json: String
    ) throws -> UnifiedAudioTransition {
        try mushafPlayerProvideTimestampsJson(rewayatId: rewayatId, surah: surah, json: json)
    }

    public func m4MushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (rewayatId, timedOut)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerSetRepeatCounts(
        verseRepeat: UInt32,
        rangeRepeat: UInt32
    ) throws -> UnifiedAudioTransition {
        _ = (verseRepeat, rangeRepeat)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerSetRange(
        rangeStartSurah: UInt16?,
        rangeStartAyah: UInt16?,
        rangeEndSurah: UInt16?,
        rangeEndAyah: UInt16?
    ) throws -> UnifiedAudioTransition {
        _ = (rangeStartSurah, rangeStartAyah, rangeEndSurah, rangeEndAyah)
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerOnLoadFailed(errorMessage: String) throws -> UnifiedAudioTransition {
        try m4AudioUnifiedOnLoadFailed(source: .mushaf, errorMessage: errorMessage)
    }

    public func m4MushafPlayerTick(positionMs: UInt64) throws -> UnifiedAudioTransition {
        _ = positionMs
        return try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerNextVerse() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerPreviousVerse() throws -> UnifiedAudioTransition {
        try audioUnifiedSnapshot()
    }

    public func m4MushafPlayerOnSurahEnded() throws -> UnifiedAudioTransition {
        try mushafPlayerStop()
    }

    public func m4MushafPlayerSetRate(_ rate: Float) throws -> UnifiedAudioTransition {
        try audioUnifiedDispatch(command: .setRate(rate: rate))
    }

    public func m4MushafPlayerPause() throws -> UnifiedAudioTransition {
        try mushafPlayerPause()
    }

    public func m4MushafPlayerResume() throws -> UnifiedAudioTransition {
        try mushafPlayerResume()
    }

    public func m4MushafPlayerStop() throws -> UnifiedAudioTransition {
        try mushafPlayerStop()
    }

    public func m4ConfigureTimestampsCacheDb(dbPath: String) throws { _ = dbPath }
    public func m4TimestampsCacheSurahJson(rewayatId: String, surah: UInt16, json: String, source: String) throws -> UInt32 { 0 }
    public func m4TimestampsIsSurahCachedLocally(rewayatId: String, surah: UInt16) -> Bool { false }
    public func m4TimestampsLocalSurahStatus(rewayatId: String, surah: UInt16) -> LocalTimestampsStatusModel {
        LocalTimestampsStatusModel(isCached: false, isFresh: false, dataVersion: 0, source: nil)
    }
    public func m4TimestampsRawForSurah(rewayatId: String, surah: UInt16) throws -> [RawAyahTimingModel] { [] }
    public func m4TimingMapHafsToRewayah(rewayah: RewayahId, surah: UInt16, timings: [AyahTimingModel]) throws -> SurahTimingMappingModel {
        SurahTimingMappingModel(
            surah: surah,
            mode: .hafs,
            reciterRewayahSlug: "hafs",
            reason: "preview",
            needsSetClass: false,
            hasBasmalaIntro: surah >= 2 && surah <= 114 && surah != 9,
            entries: []
        )
    }
    public func m4TimingResolveSurahNumbering(rewayatId: String, surah: UInt16, timingsJson: String, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> SurahTimingMappingModel {
        try m4TimingMapHafsToRewayah(rewayah: mushafRewayah, surah: surah, timings: [])
    }
    public func m4TimingResolveLocalSurahNumbering(rewayatId: String, surah: UInt16, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> SurahTimingMappingModel? { nil }
    public func m4TimingLookupAyahAtPosition(rewayatId: String, surah: UInt16, positionMs: UInt64, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> MappedAyahTimingModel? { nil }
    public func m4TimingTrackPositionCached(rewayatId: String, surah: UInt16, positionMs: UInt64, reciterRewayahName: String?, mushafRewayah: RewayahId) throws -> TrackedPositionResultModel {
        TrackedPositionResultModel(mode: .disabled, inBasmalaIntro: false, activeAyah: nil)
    }
    public func m4TimingLookupWordAtPosition(segments: [WordTimingSegmentModel], positionMs: UInt64) -> WordTimingSegmentModel? {
        let sorted = segments.sorted { ($0.timestampFromMs, $0.wordPosition) < ($1.timestampFromMs, $1.wordPosition) }
        guard !sorted.isEmpty, positionMs >= sorted[0].timestampFromMs else { return nil }
        guard let candidate = sorted.last(where: { $0.timestampFromMs <= positionMs }) else { return nil }
        if candidate.timestampToMs > candidate.timestampFromMs && positionMs >= candidate.timestampToMs {
            return nil
        }
        return candidate
    }
    public func m4TimingIsInBasmalaIntro(surah: UInt16, timings: [RawAyahTimingModel], positionMs: UInt64) -> Bool {
        guard surah >= 2, surah <= 114, surah != 9 else { return false }
        guard let first = timings.first(where: { $0.ayah > 0 }) else { return false }
        return positionMs < first.timestampFromMs
    }
    public func m4TimingStartEntryForHafsAyah(rewayatId: String, surah: UInt16, hafsAyah: UInt16, reciterRewayahName: String?) throws -> RawAyahTimingModel? { nil }
    public func m4TimingEntryRangeForHafsAyah(rewayatId: String, surah: UInt16, hafsAyah: UInt16, reciterRewayahName: String?) throws -> EntryAyahRangeModel? { nil }
    public func m4TimingDiscriminatingSampleSurahs(rewayah: RewayahId) -> [UInt16] { [] }
    public func m4TimingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?) -> [UInt16] { [] }
    public func m4TimingCompleteSetVote(rewayatId: String, reciterRewayahName: String?, timedOut: Bool) throws -> TimingSetClassKind { .unknown }
    public func m4TimingRememberRewayah(rewayatId: String, rewayahName: String) throws -> String? { nil }
    public func m4TimingGetRememberedRewayah(rewayatId: String) -> String? { nil }
    public func m4TimingKnownSetClass(rewayatId: String, reciterRewayahName: String?) -> TimingSetClassKind? { nil }

    public func m4AudioSetCarMode(_ enabled: Bool) throws -> UnifiedAudioTransition {
        lock.withLock {
            carMode = enabled
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioSetCarAyahLabel(_ label: String?) throws -> UnifiedAudioTransition {
        lock.withLock {
            carAyahLabel = label
            return unifiedSnapshotLocked(effects: [])
        }
    }

    public func m4AudioSkipMushafVerseIfHeld(forward: Bool) throws -> UnifiedAudioTransition? {
        _ = forward
        return nil
    }

    public func m4AudioPlaybackSpeedPresets() -> PlaybackSpeedPresetsModel { .canonical }
    public func m4AudioSleepTimerPresets() -> SleepTimerPresetsModel { .canonical }

    public func m4AudioSelectedSleepTimerOption() throws -> String? {
        lock.withLock {
            guard let timer = sleepTimer else { return nil }
            switch timer.mode {
            case .endOfSurah: return "endOfSurah"
            case let .minutes(m): return "\(m)"
            }
        }
    }

    public func m4AudioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Bool
    ) -> ResolvedTrackRewayahModel {
        ResolvedTrackRewayahModel(
            rewayah: .hafs,
            canonicalSlug: "hafs",
            shortLabel: "Hafs",
            isFallback: hadExplicitRewayah
        )
    }

    public func m4AudioReportSavedRewayahFallback(fromRewayah: RewayahId) throws -> UnifiedAudioTransition {
        let base = try audioUnifiedSnapshot()
        let notice = AudioNoticeModel(
            kind: .savedRewayahFallback,
            preset: .error,
            title: "Couldn't load \(fromRewayah.displayNameEn)",
            message: "Showing Hafs instead.",
            rewayah: fromRewayah,
            dedupeKey: "saved-fallback|\(fromRewayah.rawValue)"
        )
        return UnifiedAudioTransition(
            activeChannel: base.activeChannel,
            playbackState: base.playbackState,
            mushafState: base.mushafState,
            adhkarSession: base.adhkarSession,
            wordState: base.wordState,
            ambientMixer: base.ambientMixer,
            micActive: base.micActive,
            sessionMode: base.sessionMode,
            lockScreen: base.lockScreen,
            capabilities: base.capabilities,
            sleepTimer: base.sleepTimer,
            carMode: base.carMode,
            adhkarTrackControls: base.adhkarTrackControls,
            notices: [notice],
            effects: base.effects
        )
    }

    public func m4AudioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Bool
    ) throws -> UnifiedAudioTransition {
        _ = (source, buffering)
        return try audioUnifiedSnapshot()
    }

    public func m4AudioUnifiedOnExternalPause(source: AudioSourceKind) throws -> UnifiedAudioTransition {
        _ = source
        return try audioUnifiedDispatch(command: .pause)
    }

    public func m4RewayahVerseUnitsForSurah(rewayah: RewayahId, surah: UInt16) throws -> [VerseUnitModel] {
        _ = (rewayah, surah)
        return []
    }

    public func m4PlayerRewayahSurahVerses(rewayah: RewayahId, surah: UInt16) throws -> [PlayerRewayahVerseModel] {
        _ = (rewayah, surah)
        return []
    }
}
#endif
