import Foundation

/// Protocol mirroring the generated Rust UniFFI `BayaanFFI.BayaanEngine` surface 1:1.
///
/// Production code MUST use `UniFfiBayaanEngine` (`BayaanRustBridge`) backed by Rust.
/// `PreviewBayaanEngine` is strictly `#if DEBUG` for SwiftUI `#Preview` blocks only.
public protocol BayaanEngineProtocol:
    BayaanAudioBridge,
    BayaanBrowseBridge,
    BayaanHomeBridge,
    BayaanCollectionBridge,
    BayaanDownloadsBridge,
    BayaanUploadsBridge,
    BayaanShareCardBridge,
    BayaanLocalizationBridge,
    BayaanStorageBridge,
    BayaanStudyContentBridge,
    BayaanSettingsBridge,
    BayaanShellBridge,
    BayaanWidgetsBridge,
    BayaanCarPlayBridge,
    BayaanMigrationBridge,
    BayaanRemindersBridge,
    AnyObject,
    Sendable
{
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
    func pageForHizb(hizb: UInt8, script: MushafScript) throws -> UInt16
    func parseNavigationCommand(input: String, script: MushafScript?) -> NavigationCommand?
    /// `parseNavigationCommand` for a reader showing `rewayah`: a typed surah and ayah name that
    /// rewayah's own verse.
    func parseNavigationCommandForRewayah(
        input: String,
        script: MushafScript?,
        rewayah: RewayahId
    ) -> RewayahNavigationCommand?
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

    /// `false` when the user database could not save it.
    @discardableResult
    func addBookmark(_ bookmark: Bookmark) -> Bool
    func removeBookmark(verseKey: VerseKey) -> Bool
    func listBookmarks() -> [Bookmark]
    /// `false` when the user database could not save it, so the text must stay on screen.
    @discardableResult
    func upsertNote(_ note: VerseNote) -> Bool
    func getNote(for verseKey: VerseKey) -> VerseNote?
    func upsertHighlight(_ highlight: VerseHighlight)
    func highlights(forSurah surah: UInt16) -> [VerseHighlight]
    @discardableResult
    func deleteHighlight(id: String) throws -> Bool
    @discardableResult
    func deleteHighlightsForVerse(verseKey: VerseKey) throws -> UInt32

    func getAppSettings() throws -> AppSettingsSnapshotModel
    /// The Allah-name highlight switch; turning it on brings the chosen colour back.
    @discardableResult
    func setAllahNameHighlightEnabled(_ enabled: Bool) throws -> AppSettingsSnapshotModel
    @discardableResult
    func updateAppSettings(_ patch: AppSettingsPatchModel) throws -> AppSettingsSnapshotModel
    /// Saves only this choice, which `getAppSettings` reads; the other settings stay unsaved.
    func analyticsSetConsent(_ enabled: Bool) throws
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
