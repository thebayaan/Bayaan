package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAdhkarAudioRef
import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiAllahNameSpan
import com.bayaan.core.ffi.FfiAmbientSoundId
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiAppSettingsSnapshot
import com.bayaan.core.ffi.FfiAssetLoadReport
import com.bayaan.core.ffi.FfiAudioQueueSnapshot
import com.bayaan.core.ffi.FfiAyahTheme
import com.bayaan.core.ffi.FfiAyahTiming
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiEntryAyahRange
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimestampsStatus
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafTapHit
import com.bayaan.core.ffi.FfiPageBounds
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiPageSpread
import com.bayaan.core.ffi.FfiPageThemeZebraEntry
import com.bayaan.core.ffi.FfiPlaybackSpeedPresets
import com.bayaan.core.ffi.FfiQcfLegacyCleanupReport
import com.bayaan.core.ffi.FfiQcfPage
import com.bayaan.core.ffi.FfiQcfPlacedLine
import com.bayaan.core.ffi.FfiQcfTypefaceInsertResult
import com.bayaan.core.ffi.FfiQcfWordHit
import com.bayaan.core.ffi.FfiQuranRoot
import com.bayaan.core.ffi.FfiRawAyahTiming
import com.bayaan.core.ffi.FfiReadingPageProjection
import com.bayaan.core.ffi.FfiRendererResolution
import com.bayaan.core.ffi.FfiRendererShapedPageBundle
import com.bayaan.core.ffi.FfiRepeatStudioRequest
import com.bayaan.core.ffi.FfiRepeatStudioSnapshot
import com.bayaan.core.ffi.FfiResolvedTrackRewayah
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiRootSearchHits
import com.bayaan.core.ffi.FfiSharedPhraseGroup
import com.bayaan.core.ffi.FfiSleepTimerMode
import com.bayaan.core.ffi.FfiSleepTimerPresets
import com.bayaan.core.ffi.FfiSurahTimingMapping
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.core.ffi.FfiTajweedSpan
import com.bayaan.core.ffi.FfiTimingSetClass
import com.bayaan.core.ffi.FfiTrackedPositionResult
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.ffi.FfiVerseUnitSelection
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyBooksTab
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.PlaybackState
import com.bayaan.nativeapp.core.model.RasmNote
import com.bayaan.nativeapp.core.model.Reciter
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.SearchHit
import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SimilarVerseGroup
import com.bayaan.nativeapp.core.model.SimilarVerseMatch
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTimestampHit
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import java.io.File
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Low-level synchronous adapter boundary matching the generated Rust UniFFI
 * `com.bayaan.core.ffi.BayaanEngine` (`crates/bayaan-ffi`) surface 1:1.
 *
 * Implemented for Android runtime and host-JNI unit tests by [UniFfiBayaanNativeEngine]
 * (`UniFfiBayaanNativeEngine.openFast` / `UniFfiBayaanNativeEngine.inMemory`).
 */
interface BayaanNativeEngine : NativeUserDataStore {
    val engineEvents: SharedFlow<FfiEngineEvent>
    val isHydrated: StateFlow<Boolean>

    fun hydrateBackground(cancel: FfiCancellationToken? = null): FfiAssetLoadReport
    fun assetStatus(): FfiAssetLoadReport
    fun reloadAssetsDir(cancel: FfiCancellationToken? = null): FfiAssetLoadReport?
    fun reloadEngine(): Boolean

    fun getAppSettings(): FfiAppSettingsSnapshot
    fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot
    fun getReadingThemes(): List<ReadingThemeDef>
    fun whatsNewShouldShow(currentVersion: String): Boolean
    fun whatsNewMarkSeen(version: String)
    fun coreVersion(): String
    fun storageProtectedCacheExclusions(): List<String>

    fun getSurahs(): List<SurahMeta>
    fun getSurah(surahId: Int): SurahMeta?
    fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int
    fun getPageForJuz(juzNumber: Int, script: MushafScript): Int
    fun getSupportedRewayat(): List<RewayahId>
    fun isValidMushafPage(script: MushafScript, pageNumber: Int): Boolean
    fun parseSearchJump(rawQuery: String, script: MushafScript): SearchJumpTarget?
    fun searchSurahs(query: String): List<SurahMeta>
    fun rankReciterIds(query: String): List<String>

    fun getMushafPage(pageNumber: Int, script: MushafScript, rewayah: RewayahId): PageLayout?
    fun shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        fontSizePx: Float? = null,
        cancel: FfiCancellationToken? = null,
    ): FfiRendererShapedPageBundle?
    fun resolveMushafRenderer(renderer: MushafRenderer, rewayah: RewayahId): FfiRendererResolution
    fun qcfGetPage(pageNumber: Int): FfiQcfPage?
    fun layoutQcfPageByNumber(
        pageNumber: Int,
        fontTtfBytes: ByteArray?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>
    fun layoutQcfPageFromFontFile(
        pageNumber: Int,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>
    fun patchQcfFontVariant(ttfBytes: ByteArray, variant: String): ByteArray
    fun hitTestQcfPage(pageNumber: Int, x: Float, y: Float): FfiQcfWordHit?
    fun qcfRecordTypefaceLoaded(
        pageNumber: Int,
        variant: String,
        byteSize: Long,
    ): FfiQcfTypefaceInsertResult
    fun qcfFontPathForPage(documentsDir: String, pageNumber: Int): String
    fun qcfSweepLegacyFonts(documentsDir: String): FfiQcfLegacyCleanupReport
    fun planQcfPageDownload(documentsDir: String, pageNumber: Int): DownloadPlan
    fun qcfCommitStagedFont(documentsDir: String, pageNumber: Int): String?
    fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult?
    fun hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float,
    ): FfiMushafTapHit?
    fun selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        startWordId: Long,
        currentWordId: Long? = null,
    ): FfiVerseUnitSelection?
    fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit>
    fun getPageRewayahDiffs(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): FfiPageRewayahDiffs?
    fun getPageAllahNameSpansColored(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        colorKey: String,
        darkMode: Boolean,
    ): List<FfiLineAllahNameSpans>
    fun getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Set<String>
    fun getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): List<FfiPageThemeZebraEntry>
    fun getPageDecorations(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        numbering: NumberingSystem,
    ): FfiPageDecorations?
    fun getPageSpread(script: MushafScript, pageNumber: Int): FfiPageSpread
    fun getPageBounds(script: MushafScript, pageNumber: Int): FfiPageBounds?
    fun getRewayahBasmalaText(rewayah: RewayahId, surah: Int?): String
    fun getRewayahMeta(rewayah: RewayahId): FfiRewayahMeta
    fun getAllRewayahMeta(): List<FfiRewayahMeta>
    fun getVerseHighlightPalette(): List<FfiVerseHighlightColorSpec>
    fun getAllahNameHighlightOptions(): List<FfiAllahNameHighlightOption>
    fun getTajweedRuleDefinitions(): List<FfiTajweedRuleMeta>
    fun getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        numbering: NumberingSystem,
    ): FfiReadingPageProjection?
    fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String
    fun getVerseTransliteration(verseKey: VerseKey): String
    fun getVerseTransliterationMarkup(verseKey: VerseKey): String

    fun prefetchMushafPages(pageNumber: Int, script: MushafScript, rewayah: RewayahId): List<Int>
    fun prefetchMushafNeighbors(script: MushafScript, rewayah: RewayahId, currentPage: Int): Int
    fun trimMushafCache(trimLevel: Int)

    fun searchQuran(query: String, limit: Int, offset: Int, cancel: FfiCancellationToken? = null): List<SearchHit>?
    fun getSearchHistory(scope: String): List<String>
    fun pushSearchHistory(scope: String, query: String): List<String>
    fun clearSearchHistory(scope: String)

    fun getWbwWords(verseKey: VerseKey, language: LanguageCode?): List<WbwWord>?
    fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String
    fun getWordStudy(verseKey: VerseKey): WordStudyBundle?
    fun irabForVerse(verseKey: VerseKey): List<IrabWord>
    fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage>
    fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages>
    fun getWordStudyWordsTab(verseKey: VerseKey, language: LanguageCode?): FfiWordStudyWordsTab?
    fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab?
    fun gharibForVerse(verseKey: VerseKey): List<GharibEntry>
    fun gharibSources(): List<WordStudySource>
    fun rasmForVerse(verseKey: VerseKey): List<RasmNote>
    fun rasmSources(): List<WordStudySource>
    fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>?
    fun studySimilarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch>
    fun studyHasSimilarVerses(verseKey: VerseKey): Boolean
    fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup>
    fun studyHasSharedPhrases(verseKey: VerseKey): Boolean
    fun getThemesForVerse(verseKey: VerseKey): List<String>?
    fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme>
    fun themesForSurah(surah: Int): List<FfiAyahTheme>
    fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot>
    fun mushafWordReadings(verseKey: VerseKey, wordPosition: Int): FfiWordReadingSlot?
    fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits?
    fun searchRoot(rootText: String): FfiRootSearchHits?
    fun searchAllRoots(): List<FfiQuranRoot>
    fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan>
    fun getVerseTajweedSpans(verseKey: VerseKey, text: String, darkMode: Boolean): List<FfiTajweedSpan>
    fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan>
    fun audioPlayWord(verseKey: VerseKey, wordPosition: Int, urlOverride: String?): FfiUnifiedAudioTransition

    /** Bundled and downloaded editions only; the full catalogue is read from the engine directly. */
    fun getAvailableTranslations(): List<TranslationEdition>
    /** Bundled and downloaded editions only; the full catalogue is read from the engine directly. */
    fun getAvailableTafaseer(): List<TafseerEdition>
    fun listInstalledEditionIds(): Set<String>
    fun isTafseerEditionId(identifier: String): Boolean
    fun deleteDownloadedEdition(identifier: String): Boolean
    fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation?
    fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer?
    fun getVerseTranslationsRaw(verseKey: VerseKey, editionIds: List<String>): List<FfiVerseTranslation>
    fun getVerseTafaseerRaw(verseKey: VerseKey, editionIds: List<String>): List<FfiVerseTafseer>

    fun getAdhkarCategories(): List<AdhkarCategory>
    fun getDhikrItems(categoryId: String): List<DhikrItem>

    fun getReciters(): List<Reciter>
    fun getReciter(reciterId: String): Reciter?
    fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surahId: Int): String?
    fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
        documentsDir: File,
    ): String?

    fun getDownloadedTracks(): List<AudioTrack>

    fun verseAtPositionMs(surahId: Int, reciterId: String, positionMs: Long): VerseTimestampHit?
    fun applyAudioCommand(command: AudioCommand): AudioTransition?
    fun audioState(): PlaybackState
    fun syncAudioPositionMs(source: AudioSourceKind, positionMs: Long)
    fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition
    fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition
    fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioUnifiedOnTrackReady(source: AudioSourceKind, durationMs: Long): FfiUnifiedAudioTransition
    fun audioUnifiedOnBuffering(source: AudioSourceKind, buffering: Boolean): FfiUnifiedAudioTransition
    fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioUnifiedOnLoadFailed(source: AudioSourceKind, errorMessage: String): FfiUnifiedAudioTransition
    fun audioUnifiedSyncPositionMs(source: AudioSourceKind, positionMs: Long): FfiUnifiedAudioTransition
    fun setMicActive(active: Boolean): FfiUnifiedAudioTransition
    fun audioOnWordEnded(): FfiUnifiedAudioTransition
    fun audioStopWord(): FfiUnifiedAudioTransition

    fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot
    fun audioQueueAdd(source: AudioSourceKind, tracks: List<AudioTrack>): FfiUnifiedAudioTransition
    fun audioQueuePlayNext(source: AudioSourceKind, track: AudioTrack): FfiUnifiedAudioTransition
    fun audioQueueJumpTo(source: AudioSourceKind, index: Int, autoPlay: Boolean): FfiUnifiedAudioTransition
    fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition
    fun audioQueueReorder(source: AudioSourceKind, fromIndex: Int, toIndex: Int): FfiUnifiedAudioTransition
    fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    fun audioQueueShuffleUpNext(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition
    fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition
    fun audioCycleRepeatMode(): FfiUnifiedAudioTransition
    fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition

    fun audioSetAmbient(soundId: FfiAmbientSoundId, volume: Float, enabled: Boolean): FfiUnifiedAudioTransition
    fun audioStopAllAmbient(): FfiUnifiedAudioTransition
    fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition
    fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition
    fun audioSleepTimerPresets(): FfiSleepTimerPresets
    fun audioSelectedSleepTimerOption(): String?
    fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets
    fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition
    fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition
    fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition?
    fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah
    fun audioReportSavedRewayahFallback(fromRewayah: RewayahId): FfiUnifiedAudioTransition

    fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition
    fun audioRepeatStudioStop(): FfiUnifiedAudioTransition
    fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition
    fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition
    fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot
    fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot

    fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition
    fun mushafPlayerPause(): FfiUnifiedAudioTransition
    fun mushafPlayerResume(): FfiUnifiedAudioTransition
    fun mushafPlayerStop(): FfiUnifiedAudioTransition
    fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition
    fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition
    fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition
    fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition
    fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition
    fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition
    fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition
    fun mushafPlayerSetRepeatCounts(verseRepeat: Int, rangeRepeat: Int): FfiUnifiedAudioTransition
    fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition
    fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition
    fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition?
    fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition

    fun configureTimestampsCacheDb(dbPath: String)
    fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String
    fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming>
    fun timestampsCacheSurahJson(rewayatId: String, surah: Int, json: String, source: String): Int
    fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming>
    fun timestampsRawForSurah(rewayatId: String, surah: Int): List<FfiRawAyahTiming>
    fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean
    fun timestampsLocalSurahStatus(rewayatId: String, surah: Int): FfiLocalTimestampsStatus
    fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming?
    fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping
    fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping?
    fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult
    fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming?
    fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment?
    fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean
    fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming?
    fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange?
    fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int>
    fun timingDiscriminatingSampleSurahsForRewayat(rewayatId: String, rewayah: RewayahId): List<Int>
    fun timingMissingSampleSurahs(rewayatId: String, reciterRewayahName: String?): List<Int>
    fun timingKnownSetClass(rewayatId: String, reciterRewayahName: String?): FfiTimingSetClass?
    fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass
    fun timingRememberRewayah(rewayatId: String, rewayahName: String): String?
    fun timingGetRememberedRewayah(rewayatId: String): String?
    fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping
    fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef?

    fun recordListeningHistory(entry: FfiListeningHistoryEntry, incrementPlays: Boolean)
    fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    )
    fun updateUploadListeningPosition(uploadId: String, positionMs: Long, durationMs: Long)
    fun listFavoriteSurahs(): List<FfiFavoriteSurah>
    fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean



    fun getSupportedLanguages(): List<LanguageCode>
    fun languageConfigs(): List<FfiLanguageConfig>
    fun currentLanguage(): LanguageCode
    fun setLanguage(language: LanguageCode)
    fun formatNumber(value: Long): String
    fun translate(key: String): String
    fun translateWith(key: String, params: Map<String, String>): String
    fun translatePlural(key: String, count: Long, params: Map<String, String>): String
    fun localizedString(namespace: String, key: String, fallback: String): String
}
