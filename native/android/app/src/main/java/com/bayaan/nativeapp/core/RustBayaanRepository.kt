package com.bayaan.nativeapp.core

import android.util.Log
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
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.ffi.FfiReadingAidsSettings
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
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseTafseer
import com.bayaan.core.ffi.FfiVerseTranslation
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.ffi.FfiVerseUnitSelection
import com.bayaan.core.ffi.FfiWordReadingSlot
import com.bayaan.core.ffi.FfiWordStudyBooksTab
import com.bayaan.core.ffi.FfiWordStudyWordsTab
import com.bayaan.core.ffi.FfiWordTimingSegment
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.DownloadPlan
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.AdhkarCategory
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.Bookmark
import com.bayaan.nativeapp.core.model.DhikrItem
import com.bayaan.nativeapp.core.model.GharibEntry
import com.bayaan.nativeapp.core.model.IrabPassage
import com.bayaan.nativeapp.core.model.IrabWord
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.MushafThemeMode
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
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TextDirection
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.UserPreferences
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseNote
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTimestampHit
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.Closeable
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/**
 * Low-level synchronous adapter boundary matching the generated Rust UniFFI
 * `com.bayaan.core.ffi.BayaanEngine` (`crates/bayaan-ffi`) surface 1:1.
 *
 * Implemented for Android runtime and host-JNI unit tests by [UniFfiBayaanNativeEngine]
 * (`UniFfiBayaanNativeEngine.openFast` / `UniFfiBayaanNativeEngine.inMemory`).
 */
interface BayaanNativeEngine {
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

    fun listBookmarks(): List<Bookmark>
    fun hasBookmark(anchor: String): Boolean
    fun addBookmark(bookmark: Bookmark, rewayah: RewayahId, anchor: String? = null): Boolean
    /** Removes every bookmark on the verse, those on a part of it (`S:A:W`) included, or only [anchor]'s. */
    fun removeBookmark(verseKey: VerseKey, anchor: String? = null): Boolean
    fun listNotes(): List<VerseNote>
    /** [verseKeys] are all the verses the note covers, its own verse first. */
    fun addNote(
        note: VerseNote,
        verseKeys: List<VerseKey>,
        rewayah: RewayahId,
        anchors: List<String>? = null,
    ): Boolean
    /** Changes the text only; the note keeps its verses, tags and rewayah. */
    fun updateNote(id: String, body: String, updatedAtMs: Long): Boolean
    fun getNote(id: String): VerseNote?
    fun notesForVerse(verseKey: VerseKey): List<VerseNote>
    fun deleteNote(id: String): Boolean
    fun listAllHighlights(): List<VerseHighlight>
    /** Recolours the verse's highlight or adds one. Returns the saved row, null when the write failed. */
    fun upsertHighlight(
        highlight: VerseHighlight,
        rewayah: RewayahId,
        anchor: String? = null,
    ): VerseHighlight?
    fun highlightsForSurah(surah: Int): List<VerseHighlight>
    fun deleteHighlight(id: String): Boolean
    /**
     * [surahId] is the surah the reader opened; a page can start several. Null keeps the surah
     * already saved for this page, and forgets one saved for another page.
     */
    fun saveLastReadPage(pageNumber: Int, rewayah: RewayahId, surahId: Int? = null): Boolean
    fun getLastReadPage(): Int

    fun getPreference(key: String): String? = null
    fun setPreference(key: String, value: String, updatedAtMs: Long) {}
    fun getReadingAids(language: LanguageCode): FfiReadingAidsSettings
    fun updateReadingAids(language: LanguageCode, patch: FfiReadingAidsPatch): FfiReadingAidsSettings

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

/**
 * Production [BayaanRepository] executing all Rust UniFFI calls on [ioDispatcher]
 * (`Dispatchers.IO`), hydrating settings/themes/annotations strictly from Rust `UserDb`,
 * and reacting to Rust `BayaanEngineObserver` push events ([FfiEngineEvent]).
 *
 * Zero Kotlin preview repositories, zero Kotlin API clients, zero Kotlin local JSON caches,
 * and zero hardcoded Quran catalogs exist here.
 */
class RustBayaanRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val documentsDir: File? = null,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val onLastReadPageChanged: ((page: Int, totalPages: Int, scriptName: String) -> Unit)? = null,
    private val clockMs: () -> Long = System::currentTimeMillis,
    scope: CoroutineScope? = null,
) : BayaanRepository, Closeable {

    private val repoJob = SupervisorJob(scope?.coroutineContext?.get(Job))
    private val repoScope = CoroutineScope(
        repoJob + ioDispatcher + kotlinx.coroutines.CoroutineExceptionHandler { _, _ -> },
    )

    override val engineEvents: SharedFlow<FfiEngineEvent> = nativeEngine.engineEvents
    override val isHydrated: StateFlow<Boolean> = nativeEngine.isHydrated

    private val cachedReadingThemes: List<ReadingThemeDef> = nativeEngine.getReadingThemes()
    private val cachedThemeCatalog: ReadingThemeCatalog =
        ReadingThemeCatalog.fromFfi(cachedReadingThemes)

    private val _appSettings = MutableStateFlow(nativeEngine.getAppSettings())
    private val _readingAids = MutableStateFlow(
        nativeEngine.getReadingAids(_appSettings.value.language.toAppModel()),
    )
    @Volatile
    private var explicitMushafTheme: MushafThemeMode? = null
    private val _preferences = MutableStateFlow(preferencesFrom(_appSettings.value))

    private val nativeBookmarks = MutableStateFlow(nativeEngine.listBookmarks())
    private val nativeNotes = MutableStateFlow(nativeEngine.listNotes())
    private val nativeHighlights = MutableStateFlow(nativeEngine.listAllHighlights())

    init {
        repoScope.launch(start = CoroutineStart.UNDISPATCHED) {
            nativeEngine.engineEvents.collect { event ->
                when (event) {
                    is FfiEngineEvent.UserDataChanged -> {
                        for (domain in event.domains) {
                            when (domain) {
                                FfiUserDataDomain.SETTINGS -> refreshSettingsFromRust()
                                FfiUserDataDomain.BOOKMARKS ->
                                    nativeBookmarks.value = nativeEngine.listBookmarks()
                                FfiUserDataDomain.NOTES ->
                                    nativeNotes.value = nativeEngine.listNotes()
                                FfiUserDataDomain.HIGHLIGHTS ->
                                    nativeHighlights.value = nativeEngine.listAllHighlights()
                                else -> Unit
                            }
                        }
                    }
                    else -> Unit
                }
            }
        }
    }

    override fun close() {
        repoJob.cancel()
    }

    private fun refreshSettingsFromRust() {
        val snapshot = nativeEngine.getAppSettings()
        _appSettings.value = snapshot
        _preferences.value = preferencesFrom(snapshot)
        refreshReadingAids()
    }

    /** [snapshot] with the choices that are saved outside the app settings. */
    private fun preferencesFrom(snapshot: FfiAppSettingsSnapshot): UserPreferences =
        snapshot.toUserPreferences(
            followAlongEnabled = parseFollowAlongPreference(getPreferenceSync(KEY_FOLLOW_ALONG)) ?: true,
            mushafThemeOverride = explicitMushafTheme,
            appearanceModePref = getPreferenceSync(KEY_APPEARANCE_MODE),
        )

    private fun refreshReadingAids() {
        _readingAids.value = nativeEngine.getReadingAids(_appSettings.value.language.toAppModel())
    }

    // ── Engine Lifecycle, Themes & Canonical Settings ─────────────────────────

    override fun getReadingThemes(): List<ReadingThemeDef> = cachedReadingThemes

    override fun getReadingThemeCatalog(): ReadingThemeCatalog = cachedThemeCatalog

    override fun observeAppSettings(): StateFlow<FfiAppSettingsSnapshot> = _appSettings.asStateFlow()

    override suspend fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot =
        withContext(ioDispatcher) {
            if (patch.readingThemeId != null || patch.darkReadingThemeId != null) {
                explicitMushafTheme = null
            }
            val updated = nativeEngine.updateAppSettings(patch)
            _preferences.value = preferencesFrom(updated)
            _appSettings.value = updated
            refreshReadingAids()
            updated
        }

    override suspend fun whatsNewShouldShow(currentVersion: String): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.whatsNewShouldShow(currentVersion)
        }

    override suspend fun whatsNewMarkSeen(version: String) = withContext(ioDispatcher) {
        nativeEngine.whatsNewMarkSeen(version)
    }

    // ── Surahs & Navigation Metadata ──────────────────────────────────────────

    override suspend fun getSurahs(): List<SurahMeta> = withContext(ioDispatcher) {
        nativeEngine.getSurahs()
    }

    override suspend fun getSurah(surahId: Int): SurahMeta? = withContext(ioDispatcher) {
        nativeEngine.getSurah(surahId)
    }

    override suspend fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int =
        withContext(ioDispatcher) {
            nativeEngine.getPageForVerse(verseKey, script)
        }

    override suspend fun getPageForJuz(juzNumber: Int, script: MushafScript): Int =
        withContext(ioDispatcher) {
            nativeEngine.getPageForJuz(juzNumber, script)
        }

    override suspend fun getSupportedRewayat(): List<RewayahId> = withContext(ioDispatcher) {
        nativeEngine.getSupportedRewayat()
    }

    // ── Mushaf Layout, Rust Shaping, QCF V4, Overlays & Hit-Testing ───────────

    override suspend fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout = withContext(ioDispatcher) {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        nativeEngine.getMushafPage(clamped, script, rewayah) ?: PageLayout(
            pageNumber = clamped,
            script = script,
            rewayah = rewayah,
            juzNumber = null,
            hizbNumber = null,
            lines = emptyList(),
        )
    }

    override suspend fun shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        fontSizePx: Float?,
        cancel: FfiCancellationToken?,
    ): FfiRendererShapedPageBundle? = withCancellableFfi(ioDispatcher, cancel) { token ->
        nativeEngine.shapeMushafPageForRenderer(
            renderer = renderer,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            viewportWidth = viewportWidth,
            viewportHeight = viewportHeight,
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
            fontSizePx = fontSizePx,
            cancel = token,
        )
    }

    override suspend fun resolveMushafRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ): FfiRendererResolution = withContext(ioDispatcher) {
        nativeEngine.resolveMushafRenderer(renderer, rewayah)
    }

    override fun validateMushafPage(script: MushafScript, pageNumber: Int): Boolean =
        nativeEngine.isValidMushafPage(script, pageNumber)

    override suspend fun qcfGetPage(pageNumber: Int): FfiQcfPage? = withContext(ioDispatcher) {
        nativeEngine.qcfGetPage(pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
    }

    override suspend fun layoutQcfPageByNumber(
        pageNumber: Int,
        fontTtfBytes: ByteArray?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine> = withContext(ioDispatcher) {
        nativeEngine.layoutQcfPageByNumber(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            fontTtfBytes = fontTtfBytes,
            contentWidth = contentWidth,
            contentHeight = contentHeight,
            contentMarginLeft = contentMarginLeft,
            paddingTop = paddingTop,
            baseLineHeight = baseLineHeight,
            centerOpeningPages = centerOpeningPages,
        )
    }

    override suspend fun layoutQcfPageFromFontFile(
        pageNumber: Int,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine> = withContext(ioDispatcher) {
        nativeEngine.layoutQcfPageFromFontFile(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            fontPath = fontPath,
            contentWidth = contentWidth,
            contentHeight = contentHeight,
            contentMarginLeft = contentMarginLeft,
            paddingTop = paddingTop,
            baseLineHeight = baseLineHeight,
            centerOpeningPages = centerOpeningPages,
        )
    }

    override suspend fun patchQcfFontVariant(ttfBytes: ByteArray, variant: String): ByteArray =
        withContext(ioDispatcher) {
            nativeEngine.patchQcfFontVariant(ttfBytes, variant)
        }

    override suspend fun hitTestQcfPage(pageNumber: Int, x: Float, y: Float): FfiQcfWordHit? =
        withContext(ioDispatcher) {
            nativeEngine.hitTestQcfPage(pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES), x, y)
        }

    override fun qcfRecordTypefaceLoaded(
        pageNumber: Int,
        variant: String,
        byteSize: Long,
    ): FfiQcfTypefaceInsertResult =
        nativeEngine.qcfRecordTypefaceLoaded(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            variant = variant,
            byteSize = byteSize.coerceAtLeast(0L),
        )

    override fun qcfFontPathForPage(documentsDir: String, pageNumber: Int): String =
        nativeEngine.qcfFontPathForPage(documentsDir, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))

    override suspend fun qcfSweepLegacyFonts(documentsDir: String): FfiQcfLegacyCleanupReport =
        withContext(ioDispatcher) {
            nativeEngine.qcfSweepLegacyFonts(documentsDir)
        }

    override suspend fun planQcfPageDownload(documentsDir: String, pageNumber: Int): DownloadPlan =
        withContext(ioDispatcher) {
            nativeEngine.planQcfPageDownload(documentsDir, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }

    override suspend fun qcfCommitStagedFont(documentsDir: String, pageNumber: Int): String? =
        withContext(ioDispatcher) {
            nativeEngine.qcfCommitStagedFont(documentsDir, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }

    override suspend fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult? = withContext(ioDispatcher) {
        nativeEngine.hitTestMushafPage(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            script = script,
            rewayah = rewayah,
            normalizedX = normalizedX,
            normalizedY = normalizedY,
        )
    }

    override suspend fun hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float,
    ): FfiMushafTapHit? = withContext(ioDispatcher) {
        nativeEngine.hitTestDetailed(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            viewportWidth = viewportWidth,
            viewportHeight = viewportHeight,
            x = x,
            y = y,
        )
    }

    override suspend fun selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        startWordId: Long,
        currentWordId: Long?,
    ): FfiVerseUnitSelection? = withContext(ioDispatcher) {
        nativeEngine.selectVerseUnitsInRange(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            startWordId = startWordId,
            currentWordId = currentWordId,
        )
    }

    override suspend fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
        withContext(ioDispatcher) {
            nativeEngine.rewayahVerseUnitsForSurah(rewayah, surah)
        }

    override suspend fun getPageRewayahDiffs(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): FfiPageRewayahDiffs? = withContext(ioDispatcher) {
        nativeEngine.getPageRewayahDiffs(script, rewayah, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
    }

    override suspend fun getPageAllahNameSpansColored(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        colorKey: String,
        darkMode: Boolean,
    ): List<FfiLineAllahNameSpans> = withContext(ioDispatcher) {
        nativeEngine.getPageAllahNameSpansColored(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            colorKey = colorKey,
            darkMode = darkMode,
        )
    }

    override suspend fun getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Set<String> = withContext(ioDispatcher) {
        nativeEngine.getPageAllahNameWordKeys(script, rewayah, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
    }

    override suspend fun getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): List<FfiPageThemeZebraEntry> = withContext(ioDispatcher) {
        nativeEngine.getPageThemeZebraEntries(script, rewayah, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
    }

    override suspend fun getPageDecorations(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        numbering: NumberingSystem,
    ): FfiPageDecorations? = withContext(ioDispatcher) {
        nativeEngine.getPageDecorations(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            numbering = numbering,
        )
    }

    override suspend fun getPageSpread(script: MushafScript, pageNumber: Int): FfiPageSpread =
        withContext(ioDispatcher) {
            nativeEngine.getPageSpread(script, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }

    override suspend fun getPageBounds(script: MushafScript, pageNumber: Int): FfiPageBounds? =
        withContext(ioDispatcher) {
            nativeEngine.getPageBounds(script, pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES))
        }

    override suspend fun getRewayahBasmalaText(rewayah: RewayahId, surah: Int?): String =
        withContext(ioDispatcher) {
            nativeEngine.getRewayahBasmalaText(rewayah, surah)
        }

    override suspend fun getRewayahMeta(rewayah: RewayahId): FfiRewayahMeta =
        withContext(ioDispatcher) {
            nativeEngine.getRewayahMeta(rewayah)
        }

    override suspend fun getAllRewayahMeta(): List<FfiRewayahMeta> = withContext(ioDispatcher) {
        nativeEngine.getAllRewayahMeta()
    }

    override fun getVerseHighlightPalette(): List<FfiVerseHighlightColorSpec> =
        nativeEngine.getVerseHighlightPalette()

    override fun getAllahNameHighlightOptions(): List<FfiAllahNameHighlightOption> =
        nativeEngine.getAllahNameHighlightOptions()

    override fun getTajweedRuleDefinitions(): List<FfiTajweedRuleMeta> =
        nativeEngine.getTajweedRuleDefinitions()

    override suspend fun getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        numbering: NumberingSystem,
    ): FfiReadingPageProjection? = withContext(ioDispatcher) {
        nativeEngine.getVerseByVersePage(
            script = script,
            rewayah = rewayah,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES),
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
            numbering = numbering,
        )
    }

    override suspend fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String =
        withContext(ioDispatcher) {
            nativeEngine.getVerseArabicText(rewayah, verseKey)
        }

    override suspend fun getVerseTransliteration(verseKey: VerseKey): String =
        withContext(ioDispatcher) {
            nativeEngine.getVerseTransliteration(verseKey)
        }

    override suspend fun prefetchMushafNeighbors(
        script: MushafScript,
        rewayah: RewayahId,
        currentPage: Int,
    ): Int = withContext(ioDispatcher) {
        nativeEngine.prefetchMushafNeighbors(script, rewayah, currentPage.coerceIn(1, TOTAL_MUSHAF_PAGES))
    }

    override fun onMemoryPressure(trimLevel: Int) {
        nativeEngine.trimMushafCache(trimLevel)
    }

    // ── Search & Instant Command Jumps ────────────────────────────────────────

    override suspend fun parseSearchJump(
        rawQuery: String,
        script: MushafScript,
    ): SearchJumpTarget? = withContext(ioDispatcher) {
        nativeEngine.parseSearchJump(rawQuery, script)
    }

    override suspend fun searchSurahs(query: String): List<SurahMeta> = withContext(ioDispatcher) {
        if (query.isBlank()) emptyList() else nativeEngine.searchSurahs(query)
    }

    override suspend fun rankReciterIds(query: String): List<String> = withContext(ioDispatcher) {
        if (query.isBlank()) emptyList() else nativeEngine.rankReciterIds(query)
    }

    override suspend fun searchQuran(query: String, limit: Int, offset: Int): List<SearchHit> =
        searchQuranCancellable(query, limit, offset, null)

    override suspend fun searchQuranCancellable(
        query: String,
        limit: Int,
        offset: Int,
        cancel: FfiCancellationToken?,
    ): List<SearchHit> = withCancellableFfi(ioDispatcher, cancel) { token ->
        nativeEngine.searchQuran(query, limit, offset, token).orEmpty()
    }

    override suspend fun getSearchHistory(scope: String): List<String> = withContext(ioDispatcher) {
        nativeEngine.getSearchHistory(scope)
    }

    override suspend fun pushSearchHistory(scope: String, query: String): List<String> =
        withContext(ioDispatcher) {
            nativeEngine.pushSearchHistory(scope, query)
        }

    override suspend fun clearSearchHistory(scope: String) = withContext(ioDispatcher) {
        nativeEngine.clearSearchHistory(scope)
    }

    // ── All 11 Verse Study APIs ───────────────────────────────────────────────

    override suspend fun getAvailableTranslations(): List<TranslationEdition> =
        withContext(ioDispatcher) {
            nativeEngine.getAvailableTranslations()
        }

    override suspend fun getAvailableTafaseer(): List<TafseerEdition> =
        withContext(ioDispatcher) {
            nativeEngine.getAvailableTafaseer()
        }

    override suspend fun getVerseTranslation(
        verseKey: VerseKey,
        editionId: String,
    ): VerseTranslation = withContext(ioDispatcher) {
        nativeEngine.getVerseTranslation(verseKey, editionId) ?: VerseTranslation(
            verseKey = verseKey,
            editionId = editionId,
            editionName = editionId,
            text = "",
            direction = TextDirection.LTR,
        )
    }

    override suspend fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer =
        withContext(ioDispatcher) {
            nativeEngine.getVerseTafseer(verseKey, editionId) ?: VerseTafseer(
                verseKey = verseKey,
                editionId = editionId,
                editionName = editionId,
                authorName = "",
                text = "",
                direction = TextDirection.LTR,
            )
        }

    override suspend fun getWbwWords(verseKey: VerseKey, language: LanguageCode): List<WbwWord> =
        withContext(ioDispatcher) {
            nativeEngine.getWbwWords(verseKey, language).orEmpty()
        }

    override suspend fun getWordStudy(verseKey: VerseKey): WordStudyBundle =
        withContext(ioDispatcher) {
            nativeEngine.getWordStudy(verseKey) ?: WordStudyBundle(
                verseKey = verseKey,
                irabWords = emptyList(),
                irabPassages = emptyList(),
                gharibEntries = emptyList(),
                rasmNotes = emptyList(),
                sources = emptyList(),
            )
        }

    override suspend fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup> =
        withContext(ioDispatcher) {
            nativeEngine.getSimilarVerses(verseKey).orEmpty()
        }

    override suspend fun verseTranslations(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation> = withContext(ioDispatcher) {
        nativeEngine.getVerseTranslationsRaw(verseKey, editionIds)
    }

    override suspend fun verseTafseers(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer> = withContext(ioDispatcher) {
        nativeEngine.getVerseTafaseerRaw(verseKey, editionIds)
    }

    override suspend fun wbwForVerse(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): List<WbwWord> = withContext(ioDispatcher) {
        nativeEngine.getWbwWords(verseKey, language).orEmpty()
    }

    override fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String =
        nativeEngine.wordAudioUrl(surah, ayah, wordPosition)

    override suspend fun irabForVerse(verseKey: VerseKey): List<IrabWord> =
        withContext(ioDispatcher) {
            nativeEngine.irabForVerse(verseKey)
        }

    override suspend fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage> =
        withContext(ioDispatcher) {
            nativeEngine.irabPassagesForVerse(verseKey)
        }

    override suspend fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages> =
        withContext(ioDispatcher) {
            nativeEngine.irabBookPassagesForVerses(verseKeys)
        }

    override suspend fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): FfiWordStudyWordsTab? = withContext(ioDispatcher) {
        nativeEngine.getWordStudyWordsTab(verseKey, language)
    }

    override suspend fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab? =
        withContext(ioDispatcher) {
            nativeEngine.getWordStudyBooksTab(verseKeys)
        }

    override suspend fun gharibForVerse(verseKey: VerseKey): List<GharibEntry> =
        withContext(ioDispatcher) {
            nativeEngine.gharibForVerse(verseKey)
        }

    override suspend fun gharibSources(): List<WordStudySource> = withContext(ioDispatcher) {
        nativeEngine.gharibSources()
    }

    override suspend fun rasmForVerse(verseKey: VerseKey): List<RasmNote> =
        withContext(ioDispatcher) {
            nativeEngine.rasmForVerse(verseKey)
        }

    override suspend fun rasmSources(): List<WordStudySource> = withContext(ioDispatcher) {
        nativeEngine.rasmSources()
    }

    override suspend fun similarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch> =
        withContext(ioDispatcher) {
            nativeEngine.studySimilarVerses(verseKey, minScore)
        }

    override suspend fun studyHasSimilarVerses(verseKey: VerseKey): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.studyHasSimilarVerses(verseKey)
        }

    override suspend fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup> =
        withContext(ioDispatcher) {
            nativeEngine.studySharedPhrases(verseKey)
        }

    override suspend fun studyHasSharedPhrases(verseKey: VerseKey): Boolean =
        withContext(ioDispatcher) {
            nativeEngine.studyHasSharedPhrases(verseKey)
        }

    override suspend fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme> =
        withContext(ioDispatcher) {
            nativeEngine.themesForVerse(verseKey)
        }

    override suspend fun themesForSurah(surah: Int): List<FfiAyahTheme> =
        withContext(ioDispatcher) {
            nativeEngine.themesForSurah(surah)
        }

    override suspend fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot> =
        withContext(ioDispatcher) {
            nativeEngine.mushafVerseReadings(verseKey)
        }

    override suspend fun mushafWordReadings(
        verseKey: VerseKey,
        wordPosition: Int,
    ): FfiWordReadingSlot? = withContext(ioDispatcher) {
        nativeEngine.mushafWordReadings(verseKey, wordPosition)
    }

    override suspend fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits? =
        withContext(ioDispatcher) {
            nativeEngine.searchRootById(rootId, lemmaId)
        }

    override suspend fun searchRoot(rootText: String): FfiRootSearchHits? =
        withContext(ioDispatcher) {
            nativeEngine.searchRoot(rootText)
        }

    override suspend fun searchAllRoots(): List<FfiQuranRoot> = withContext(ioDispatcher) {
        nativeEngine.searchAllRoots()
    }

    override fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan> =
        nativeEngine.analyzeTextTajweedSpans(text, darkMode)

    override suspend fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        darkMode: Boolean,
    ): List<FfiTajweedSpan> = withContext(ioDispatcher) {
        nativeEngine.getVerseTajweedSpans(verseKey, text, darkMode)
    }

    override fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan> =
        nativeEngine.findTextAllahNameSpans(text)

    override suspend fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String?,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioPlayWord(verseKey, wordPosition, urlOverride)
    }

    // ── User Collection (100% Rust WAL UserDb) ────────────────────────────────

    override fun observeBookmarks(): Flow<List<Bookmark>> = nativeBookmarks.asStateFlow()

    override suspend fun toggleBookmark(
        verseKey: VerseKey,
        pageNumber: Int?,
        label: String?,
        rewayah: RewayahId?,
        anchor: String?,
    ): Boolean = withContext(ioDispatcher) {
        fun isBookmarked(): Boolean = if (anchor != null) {
            nativeEngine.hasBookmark(anchor)
        } else {
            nativeEngine.listBookmarks().any { it.verseKey == verseKey }
        }
        val existing = isBookmarked()
        val persisted = if (existing) {
            nativeEngine.removeBookmark(verseKey, anchor)
        } else {
            val now = clockMs()
            nativeEngine.addBookmark(
                Bookmark(
                    id = "bm_" + (anchor ?: verseKey.asKeyString()).replace(':', '_'),
                    verseKey = verseKey,
                    pageNumber = pageNumber?.coerceIn(1, TOTAL_MUSHAF_PAGES),
                    folderId = null,
                    label = label,
                    createdAtMs = now,
                    updatedAtMs = now,
                ),
                rewayah = rewayah ?: _preferences.value.rewayah,
                anchor = anchor,
            )
        }
        nativeBookmarks.value = nativeEngine.listBookmarks()
        if (!persisted) {
            Log.w(TAG, "toggleBookmark write returned false for $verseKey (wasBookmarked=$existing)")
        }
        isBookmarked()
    }

    override fun observeNotes(): Flow<List<VerseNote>> = nativeNotes.asStateFlow()

    override suspend fun getNoteForVerse(verseKey: VerseKey): VerseNote? =
        withContext(ioDispatcher) {
            nativeEngine.notesForVerse(verseKey).firstOrNull()
        }

    override suspend fun getNotesForVerse(verseKey: VerseKey): List<VerseNote> =
        withContext(ioDispatcher) {
            nativeEngine.notesForVerse(verseKey)
        }

    override suspend fun saveNote(
        verseKey: VerseKey,
        body: String,
        tags: List<String>,
        rewayah: RewayahId?,
    ): VerseNote = withContext(ioDispatcher) {
        val existing = nativeEngine.notesForVerse(verseKey).firstOrNull()
        val saved = if (existing != null) {
            updateNote(existing.id, body)
        } else {
            val rangeTag = tags.firstOrNull { it.startsWith(NOTE_RANGE_TAG) }
            val range = rangeTag?.removePrefix(NOTE_RANGE_TAG)?.split(',')?.mapNotNull { VerseKey.parse(it) }
            if (range.isNullOrEmpty()) {
                addNote(listOf(verseKey), body, tags, rewayah)
            } else {
                addNote(range, body, tags.filterNot { it == rangeTag }, rewayah)
            }
        }
        saved ?: existing?.copy(body = body) ?: newNote(verseKey, body, tags)
    }

    override suspend fun addNote(
        verseKeys: List<VerseKey>,
        body: String,
        tags: List<String>,
        rewayah: RewayahId?,
        anchors: List<String>?,
    ): VerseNote? = withContext(ioDispatcher) {
        val keys = verseKeys.distinct()
        val first = keys.firstOrNull() ?: return@withContext null
        val savedRewayah = rewayah ?: _preferences.value.rewayah
        val savedKeys = anchors?.takeIf { it.isNotEmpty() } ?: keys.map { it.asKeyString() }
        val note = newNote(first, body, tags)
            .copy(rewayah = savedRewayah, anchor = savedKeys.first(), anchors = savedKeys)
        val persisted = nativeEngine.addNote(note, keys, savedRewayah, anchors)
        nativeNotes.value = nativeEngine.listNotes()
        note.takeIf { persisted }
    }

    override suspend fun updateNote(noteId: String, body: String): VerseNote? =
        withContext(ioDispatcher) {
            val persisted = nativeEngine.updateNote(noteId, body, clockMs())
            nativeNotes.value = nativeEngine.listNotes()
            if (persisted) nativeEngine.getNote(noteId) else null
        }

    private fun newNote(verseKey: VerseKey, body: String, tags: List<String>): VerseNote {
        val now = clockMs()
        return VerseNote(
            id = "note_${UUID.randomUUID()}",
            verseKey = verseKey,
            body = body,
            tags = tags,
            createdAtMs = now,
            updatedAtMs = now,
        )
    }

    override suspend fun deleteNote(noteId: String) = withContext(ioDispatcher) {
        if (!nativeEngine.deleteNote(noteId)) {
            Log.w(TAG, "deleteNote returned false for noteId=$noteId")
        }
        nativeNotes.value = nativeEngine.listNotes()
    }

    override fun observeHighlights(): Flow<List<VerseHighlight>> = nativeHighlights.asStateFlow()

    override suspend fun setHighlight(
        verseKey: VerseKey,
        colorHex: String,
        wordFrom: Int?,
        wordTo: Int?,
        rewayah: RewayahId?,
        anchor: String?,
    ): VerseHighlight? = withContext(ioDispatcher) {
        val now = clockMs()
        val highlight = VerseHighlight(
            id = "hl_" + (anchor ?: verseKey.asKeyString()).replace(':', '_'),
            verseKey = verseKey,
            wordFrom = wordFrom,
            wordTo = wordTo,
            colorHex = colorHex,
            createdAtMs = now,
            updatedAtMs = now,
        )
        val saved = nativeEngine.upsertHighlight(highlight, rewayah ?: _preferences.value.rewayah, anchor)
        if (saved == null) {
            Log.w(TAG, "setHighlight failed to persist highlight ${highlight.id} for $verseKey")
        }
        nativeHighlights.value = nativeEngine.listAllHighlights()
        saved
    }

    override suspend fun removeHighlight(highlightId: String) = withContext(ioDispatcher) {
        if (!nativeEngine.deleteHighlight(highlightId)) {
            Log.w(TAG, "removeHighlight returned false for highlightId=$highlightId")
        }
        nativeHighlights.value = nativeEngine.listAllHighlights()
    }

    override suspend fun getLastReadPage(): Int = withContext(ioDispatcher) {
        nativeEngine.getLastReadPage()
    }

    override suspend fun setLastReadPage(pageNumber: Int, surahId: Int?) {
        withContext(ioDispatcher) {
            val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
            val prefs = _preferences.value
            if (!nativeEngine.saveLastReadPage(clamped, prefs.rewayah, surahId)) {
                Log.w(TAG, "setLastReadPage failed to persist page=$clamped")
            }
            onLastReadPageChanged?.invoke(
                clamped,
                TOTAL_MUSHAF_PAGES,
                prefs.mushafScript.displayName,
            )
        }
    }

    // ── Hisnul Muslim Adhkar ──────────────────────────────────────────────────

    override suspend fun getAdhkarCategories(): List<AdhkarCategory> = withContext(ioDispatcher) {
        nativeEngine.getAdhkarCategories()
    }

    override suspend fun getDhikrItems(categoryId: String): List<DhikrItem> =
        withContext(ioDispatcher) {
            nativeEngine.getDhikrItems(categoryId)
        }

    // ── Localization & Preferences (Single Source of Truth in Rust UserDb) ────

    override fun observePreferences(): StateFlow<UserPreferences> = _preferences.asStateFlow()

    override fun getPreferenceSync(key: String): String? =
        runCatching { nativeEngine.getPreference(key) }.getOrNull()

    override suspend fun getPreference(key: String): String? = withContext(ioDispatcher) {
        runCatching { nativeEngine.getPreference(key) }.getOrNull()
    }

    override suspend fun setPreference(key: String, value: String) {
        withContext(ioDispatcher) {
            runCatching { nativeEngine.setPreference(key, value, clockMs()) }
            if (key == KEY_APPEARANCE_MODE || key == KEY_FOLLOW_ALONG) {
                refreshSettingsFromRust()
            }
        }
    }

    override suspend fun updatePreferences(transform: (UserPreferences) -> UserPreferences) {
        withContext(ioDispatcher) {
            val current = _preferences.value
            val next = transform(current)
            val resolvedLightTheme = when {
                next.readingThemeId != current.readingThemeId -> next.readingThemeId
                next.mushafTheme != current.mushafTheme -> when (next.mushafTheme) {
                    MushafThemeMode.LIGHT -> "default"
                    MushafThemeMode.SEPIA -> "parchment"
                    MushafThemeMode.PARCHMENT -> "default"
                    MushafThemeMode.DARK -> null
                }
                else -> null
            }
            val resolvedDarkTheme = when {
                next.darkReadingThemeId != current.darkReadingThemeId -> next.darkReadingThemeId
                next.mushafTheme != current.mushafTheme && next.mushafTheme == MushafThemeMode.DARK -> "dark-default"
                else -> null
            }
            val translationIds = when {
                next.activeTranslationIds != current.activeTranslationIds -> next.activeTranslationIds
                next.translationEditionId != current.translationEditionId -> listOf(next.translationEditionId)
                else -> null
            }
            val patch = appSettingsPatch(
                language = next.language.takeIf { it != current.language }?.toFfi(),
                readingThemeId = resolvedLightTheme,
                darkReadingThemeId = resolvedDarkTheme,
                mushafScript = next.mushafScript.takeIf { it != current.mushafScript }?.toFfi(),
                rewayah = next.rewayah.takeIf { it != current.rewayah }?.toFfi(),
                tajweedEnabled = next.tajweedEnabled.takeIf { it != current.tajweedEnabled },
                rewayahHighlightsEnabled = next.rewayahHighlightsEnabled.takeIf { it != current.rewayahHighlightsEnabled },
                setAllahNameHighlight = next.allahNameHighlightColorKey != current.allahNameHighlightColorKey,
                allahNameHighlightColor = next.allahNameHighlightColorKey?.toFfiAllahNameHighlightColor(),
                keepScreenAwake = next.keepScreenAwake.takeIf { it != current.keepScreenAwake },
                arabicFontScale = next.arabicFontScale.takeIf { it != current.arabicFontScale },
                translationFontScale = next.translationFontScale.takeIf { it != current.translationFontScale },
                activeTranslationIds = translationIds,
                setActiveTafseer = next.tafseerEditionId != current.tafseerEditionId,
                activeTafseerId = next.tafseerEditionId.takeIf { it != current.tafseerEditionId },
                setDefaultReciter = next.reciterId != current.reciterId || next.defaultRewayatId != current.defaultRewayatId,
                defaultReciterId = next.reciterId.takeIf { it.isNotBlank() },
                defaultRewayatId = next.defaultRewayatId,
                playbackSpeed = next.playbackSpeed.takeIf { it != current.playbackSpeed },
                hapticsEnabled = next.hapticsEnabled.takeIf { it != current.hapticsEnabled },
                analyticsConsent = next.analyticsConsent.takeIf { it != current.analyticsConsent },
            )
            if (next.mushafTheme != current.mushafTheme) {
                explicitMushafTheme = next.mushafTheme
            } else if (next.readingThemeId != current.readingThemeId) {
                explicitMushafTheme = null
            }
            // Before updateAppSettings: its change event makes the preferences read this again.
            if (next.followAlongEnabled != current.followAlongEnabled) {
                nativeEngine.setPreference(
                    KEY_FOLLOW_ALONG,
                    """{"state":{"followAlongEnabled":${next.followAlongEnabled}},"version":0}""",
                    clockMs(),
                )
            }
            val updated = nativeEngine.updateAppSettings(patch)
            _appSettings.value = updated
            _preferences.value = preferencesFrom(updated)
            refreshReadingAids()
        }
    }

    override fun observeReadingAids(): StateFlow<FfiReadingAidsSettings> = _readingAids.asStateFlow()

    override suspend fun updateReadingAids(patch: FfiReadingAidsPatch) {
        withContext(ioDispatcher) {
            nativeEngine.updateReadingAids(_appSettings.value.language.toAppModel(), patch)
            refreshReadingAids()
        }
    }

    override suspend fun getSupportedLanguages(): List<LanguageCode> = withContext(ioDispatcher) {
        nativeEngine.getSupportedLanguages()
    }

    override fun localizedString(namespace: String, key: String, fallback: String): String =
        nativeEngine.localizedString(namespace, key, fallback)

    override fun formatNumber(value: Long): String = nativeEngine.formatNumber(value)

    // ── Reciters, Downloads, Timestamps & Audio Coordinator ───────────────────

    override suspend fun getReciters(): List<Reciter> = withContext(ioDispatcher) {
        nativeEngine.getReciters()
    }

    override suspend fun getReciter(reciterId: String): Reciter? = withContext(ioDispatcher) {
        nativeEngine.getReciter(reciterId)
    }

    override suspend fun getDownloadedTracks(): List<AudioTrack> = withContext(ioDispatcher) {
        nativeEngine.getDownloadedTracks()
    }

    override suspend fun buildSurahTrack(
        surahId: Int,
        reciterId: String,
        rewayahId: String?,
    ): AudioTrack = withContext(ioDispatcher) {
        val surah = nativeEngine.getSurah(surahId) ?: nativeEngine.getSurahs().first()
        val reciter = nativeEngine.getReciter(reciterId) ?: replacementForMissingDefault(reciterId)
        val stream = reciter?.let {
            it.streamForSurah(surah.id, requestedId = rewayahId, savedId = savedRewayahFor(it))
        }
        val resolvedRewayahId = stream?.id ?: rewayahId
        val url = if (reciter != null && stream == null) {
            ""
        } else {
            nativeEngine.buildSurahAudioUrl(reciter?.id ?: reciterId, resolvedRewayahId, surah.id).orEmpty()
        }
        val localPath = documentsDir?.let { docs ->
            nativeEngine.resolveLocalSurahPath(
                reciterId = reciter?.id ?: reciterId,
                rewayatId = resolvedRewayahId,
                surahId = surah.id,
                documentsDir = docs,
            )
        }
        val padded = surah.id.toString().padStart(3, '0')
        AudioTrack(
            id = "${reciter?.id ?: reciterId}:${resolvedRewayahId.orEmpty()}:$padded",
            source = AudioSourceKind.MAIN,
            title = surah.name,
            subtitle = surah.nameArabic,
            artist = reciter?.name ?: reciterId,
            url = url,
            localPath = localPath,
            artworkUrl = reciter?.imageUrl,
            durationMs = null,
            surah = surah.id,
            reciterId = reciter?.id ?: reciterId,
            rewayahId = resolvedRewayahId,
        )
    }

    /**
     * The default reciter for a blank id, or for a default who left the catalogue. Any other unknown
     * id stays unknown.
     */
    private fun replacementForMissingDefault(reciterId: String): Reciter? {
        val pickedId = _preferences.value.reciterId
        if (reciterId.isNotBlank() && reciterId != pickedId) return null
        return chooseDefaultReciter(
            pickedId = pickedId,
            byId = nativeEngine::getReciter,
            all = nativeEngine::getReciters,
            hasHafs = { reciter -> reciter.rewayat.any { it.rewayahId == RewayahId.HAFS } },
        )
    }

    private fun savedRewayahFor(reciter: Reciter): String? =
        reciterRewayahPreferenceKeys(reciter.id).firstNotNullOfOrNull { key ->
            nativeEngine.getPreference(key)?.takeIf { it.isNotBlank() }
        }

    override suspend fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
    ): String? = withContext(ioDispatcher) {
        documentsDir?.let { docs ->
            nativeEngine.resolveLocalSurahPath(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surahId = surahId,
                documentsDir = docs,
            )
        }
    }

    override suspend fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit? = withContext(ioDispatcher) {
        nativeEngine.verseAtPositionMs(surahId, reciterId, positionMs)
    }

    override suspend fun applyAudioCommand(command: AudioCommand): AudioTransition =
        withContext(ioDispatcher) {
            nativeEngine.applyAudioCommand(command) ?: AudioTransition(
                state = nativeEngine.audioState(),
                capabilities = RemoteCapabilities(),
                lockScreen = null,
                effects = emptyList(),
            )
        }

    // ── M4 Unified Rust Audio State Machine (`UnifiedAudioState`) ─────────────

    override suspend fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioUnifiedSnapshot() }

    override suspend fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioUnifiedDispatch(command) }

    override suspend fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedLoadQueue(source, tracks, startIndex, autoPlay)
    }

    override suspend fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedStartAdhkarSession(categoryId, categoryTitle, items, startIndex, autoPlay)
    }

    override suspend fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnTrackReady(source, durationMs)
    }

    override suspend fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnBuffering(source, buffering)
    }

    override suspend fun audioUnifiedOnExternalPause(
        source: AudioSourceKind,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnExternalPause(source)
    }

    override suspend fun audioUnifiedOnTrackEnded(
        source: AudioSourceKind,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnTrackEnded(source)
    }

    override suspend fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedOnLoadFailed(source, errorMessage)
    }

    override suspend fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioUnifiedSyncPositionMs(source, positionMs)
    }

    override suspend fun setMicActive(active: Boolean): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.setMicActive(active) }

    override suspend fun audioOnWordEnded(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioOnWordEnded() }

    override suspend fun audioStopWord(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioStopWord() }

    // ── Queue & Repeat Operations ─────────────────────────────────────────────

    override suspend fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot =
        withContext(ioDispatcher) { nativeEngine.audioQueueSnapshot(source) }

    override suspend fun audioQueueAdd(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueAdd(source, tracks)
    }

    override suspend fun audioQueuePlayNext(
        source: AudioSourceKind,
        track: AudioTrack,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueuePlayNext(source, track)
    }

    override suspend fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueJumpTo(source, index, autoPlay)
    }

    override suspend fun audioQueueRemove(
        source: AudioSourceKind,
        index: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueRemove(source, index)
    }

    override suspend fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueReorder(source, fromIndex, toIndex)
    }

    override suspend fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueClear(source) }

    override suspend fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueClearUpNext(source) }

    override suspend fun audioQueueShuffle(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueShuffle(source, seed)
    }

    override suspend fun audioQueueShuffleUpNext(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioQueueShuffleUpNext(source, seed)
    }

    override suspend fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioQueueUnshuffle(source) }

    override suspend fun audioCycleRepeatMode(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioCycleRepeatMode() }

    override suspend fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioSetVerseRepeatRange(source, start, end, remainingRepeats)
    }

    // ── Ambient, Sleep Timer, Playback Speed, Car Mode & Rewayah Notices ──────

    override suspend fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioSetAmbient(soundId, volume, enabled)
    }

    override suspend fun audioStopAllAmbient(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioStopAllAmbient() }

    override suspend fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetSleepTimer(mode) }

    override suspend fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioOnSleepTimerTick(elapsedMs) }

    override fun audioSleepTimerPresets(): FfiSleepTimerPresets =
        nativeEngine.audioSleepTimerPresets()

    override fun audioSelectedSleepTimerOption(): String? =
        nativeEngine.audioSelectedSleepTimerOption()

    override fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets =
        nativeEngine.audioPlaybackSpeedPresets()

    override suspend fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetCarMode(enabled) }

    override suspend fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioSetCarAyahLabel(label) }

    override suspend fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition? =
        withContext(ioDispatcher) { nativeEngine.audioSkipMushafVerseIfHeld(forward) }

    override fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah =
        nativeEngine.audioResolveTrackRewayah(rewayahName, rawRewayahId, hadExplicitRewayah)

    override suspend fun audioReportSavedRewayahFallback(
        fromRewayah: RewayahId,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioReportSavedRewayahFallback(fromRewayah)
    }

    // ── Rust-Owned Repeat Studio Controller ───────────────────────────────────

    override suspend fun audioRepeatStudioStart(
        req: FfiRepeatStudioRequest,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioStart(req)
    }

    override suspend fun audioRepeatStudioStop(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.audioRepeatStudioStop() }

    override suspend fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioTick(source, positionMs, nowMs, enforceSeekSettle)
    }

    override suspend fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioAttachTimings(surah, rewayatId, reciterRewayahName, rawTimings)
    }

    override suspend fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot = withContext(ioDispatcher) {
        nativeEngine.audioRepeatStudioSetTimings(surah, rewayatId, reciterRewayahName, rawTimings)
    }

    override suspend fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot =
        withContext(ioDispatcher) { nativeEngine.audioRepeatStudioSnapshot() }

    // ── Mushaf Ayah-by-Ayah Player ────────────────────────────────────────────

    override suspend fun mushafPlayerStart(
        req: FfiMushafPlaybackRequest,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerStart(req)
    }

    override suspend fun mushafPlayerPause(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerPause() }

    override suspend fun mushafPlayerResume(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerResume() }

    override suspend fun mushafPlayerStop(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerStop() }

    override suspend fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerNextVerse() }

    override suspend fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerPreviousVerse() }

    override suspend fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerTick(positionMs) }

    override suspend fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerOnSurahEnded() }

    override suspend fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerOnLoadFailed(errorMessage) }

    override suspend fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition =
        withContext(ioDispatcher) { nativeEngine.mushafPlayerSetRate(rate) }

    override suspend fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerSetRepeatCounts(verseRepeat, rangeRepeat)
    }

    override suspend fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerSetRange(
            rangeStartSurah,
            rangeStartAyah,
            rangeEndSurah,
            rangeEndAyah,
        )
    }

    override suspend fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerProvideTimestampsJson(rewayatId, surah, json)
    }

    override suspend fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition = withContext(ioDispatcher) {
        nativeEngine.mushafPlayerCompleteTimingVote(rewayatId, timedOut)
    }

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    override suspend fun configureTimestampsCacheDb(dbPath: String) = withContext(ioDispatcher) {
        nativeEngine.configureTimestampsCacheDb(dbPath)
    }

    override fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String =
        nativeEngine.buildTimestampsCdnUrl(rewayahId, surah)

    override suspend fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming> =
        withContext(ioDispatcher) { nativeEngine.parseCdnTimestampsJson(surah, json) }

    override suspend fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String,
    ): Int = withContext(ioDispatcher) {
        nativeEngine.timestampsCacheSurahJson(rewayatId, surah, json, source)
    }

    override suspend fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming> =
        withContext(ioDispatcher) { nativeEngine.timestampsForSurah(reciterId, surah) }

    override suspend fun timestampsRawForSurah(
        rewayatId: String,
        surah: Int,
    ): List<FfiRawAyahTiming> = withContext(ioDispatcher) {
        nativeEngine.timestampsRawForSurah(rewayatId, surah)
    }

    override fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean =
        nativeEngine.timestampsIsSurahCachedLocally(rewayatId, surah)

    override fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean =
        nativeEngine.timestampsIsSurahFreshLocally(rewayatId, surah)

    override fun timestampsLocalSurahStatus(
        rewayatId: String,
        surah: Int,
    ): FfiLocalTimestampsStatus = nativeEngine.timestampsLocalSurahStatus(rewayatId, surah)

    override suspend fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming? =
        withContext(ioDispatcher) { nativeEngine.positionForVerse(reciterId, verseKey) }

    override suspend fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping = withContext(ioDispatcher) {
        nativeEngine.timingResolveSurahNumbering(
            rewayatId,
            surah,
            timingsJson,
            reciterRewayahName,
            mushafRewayah,
        )
    }

    override suspend fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping? = withContext(ioDispatcher) {
        nativeEngine.timingResolveLocalSurahNumbering(
            rewayatId,
            surah,
            reciterRewayahName,
            mushafRewayah,
        )
    }

    override fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult = nativeEngine.timingTrackPositionCached(
        rewayatId,
        surah,
        positionMs,
        reciterRewayahName,
        mushafRewayah,
    )

    override fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming? = nativeEngine.timingLookupAyahAtPosition(
        rewayatId,
        surah,
        positionMs,
        reciterRewayahName,
        mushafRewayah,
    )

    override fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment? = nativeEngine.timingLookupWordAtPosition(segments, positionMs)

    override fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean = nativeEngine.timingIsInBasmalaIntro(surah, timings, positionMs)

    override suspend fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming? = withContext(ioDispatcher) {
        nativeEngine.timingStartEntryForHafsAyah(rewayatId, surah, hafsAyah, reciterRewayahName)
    }

    override suspend fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange? = withContext(ioDispatcher) {
        nativeEngine.timingEntryRangeForHafsAyah(rewayatId, surah, hafsAyah, reciterRewayahName)
    }

    override fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int> =
        nativeEngine.timingDiscriminatingSampleSurahs(rewayah)

    override fun timingDiscriminatingSampleSurahsForRewayat(
        rewayatId: String,
        rewayah: RewayahId,
    ): List<Int> = nativeEngine.timingDiscriminatingSampleSurahsForRewayat(rewayatId, rewayah)

    override fun timingMissingSampleSurahs(
        rewayatId: String,
        reciterRewayahName: String?,
    ): List<Int> = nativeEngine.timingMissingSampleSurahs(rewayatId, reciterRewayahName)

    override fun timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?,
    ): FfiTimingSetClass? = nativeEngine.timingKnownSetClass(rewayatId, reciterRewayahName)

    override suspend fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass = withContext(ioDispatcher) {
        nativeEngine.timingCompleteSetVote(rewayatId, reciterRewayahName, timedOut)
    }

    override suspend fun timingRememberRewayah(rewayatId: String, rewayahName: String): String? =
        withContext(ioDispatcher) { nativeEngine.timingRememberRewayah(rewayatId, rewayahName) }

    override fun timingGetRememberedRewayah(rewayatId: String): String? =
        nativeEngine.timingGetRememberedRewayah(rewayatId)

    override suspend fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping = withContext(ioDispatcher) {
        nativeEngine.timingMapHafsToRewayah(rewayah, surah, timings)
    }

    override suspend fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef? =
        withContext(ioDispatcher) { nativeEngine.resolveAdhkarAudio(superId, dhikrId) }

    // ── Listening History & Loved Tracks (Rust WAL `UserDb`) ──────────────────

    override suspend fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean,
    ) = withContext(ioDispatcher) {
        nativeEngine.recordListeningHistory(entry, incrementPlays)
    }

    override suspend fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    ) = withContext(ioDispatcher) {
        nativeEngine.updateListeningPosition(
            reciterId,
            rewayatId,
            surahNumber,
            positionMs,
            durationMs,
            updatedAtMs,
        )
    }

    override suspend fun updateUploadListeningPosition(
        uploadId: String,
        positionMs: Long,
        durationMs: Long,
    ) = withContext(ioDispatcher) {
        nativeEngine.updateUploadListeningPosition(uploadId, positionMs, durationMs)
    }

    override suspend fun listFavoriteSurahs(): List<FfiFavoriteSurah> = withContext(ioDispatcher) {
        nativeEngine.listFavoriteSurahs()
    }

    override suspend fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = withContext(ioDispatcher) {
        nativeEngine.toggleFavoriteSurah(surahNumber, reciterId, rewayatId, userRecitationId, nowMs)
    }

    private companion object {
        const val TAG = "RustBayaanRepository"

        /** A range note's verses, passed to [saveNote] as `verse_keys:S:A,S:A`. */
        const val NOTE_RANGE_TAG = "verse_keys:"

        const val KEY_APPEARANCE_MODE = "android.ui.appearance_mode"

        /** The key and JSON shape of the earlier app version, whose value is migrated as it is. */
        const val KEY_FOLLOW_ALONG = "follow-along-store"
    }
}

/** Null when nothing usable is saved. */
internal fun parseFollowAlongPreference(raw: String?): Boolean? {
    val root = raw?.let { runCatching { Json.parseToJsonElement(it) }.getOrNull() } as? JsonObject
    val state = root?.get("state") as? JsonObject
    return (state?.get("followAlongEnabled") as? JsonPrimitive)?.booleanOrNull
}

private fun FfiAppSettingsSnapshot.toUserPreferences(
    followAlongEnabled: Boolean,
    mushafThemeOverride: MushafThemeMode?,
    appearanceModePref: String?,
): UserPreferences = UserPreferences(
    language = language.toAppModel(),
    mushafScript = mushafScript.toAppModel(),
    rewayah = rewayah.toAppModel(),
    mushafTheme = mushafThemeOverride ?: when {
        appearanceModePref.equals("DARK", ignoreCase = true) -> MushafThemeMode.DARK
        readingThemeId == "parchment" -> MushafThemeMode.SEPIA
        readingThemeId in setOf("dark-default", "dark-sepia", "oled", "dark-sage", "charcoal", "indigo", "dark-amber") ->
            MushafThemeMode.DARK
        else -> MushafThemeMode.PARCHMENT
    },
    readingThemeId = readingThemeId,
    darkReadingThemeId = darkReadingThemeId,
    translationEditionId = activeTranslationIds.firstOrNull() ?: "saheeh",
    activeTranslationIds = activeTranslationIds,
    tafseerEditionId = activeTafseerId ?: "169",
    reciterId = defaultReciterId?.takeIf { it.isNotBlank() } ?: BUILT_IN_DEFAULT_RECITER_ID,
    defaultRewayatId = defaultRewayatId,
    followAlongEnabled = followAlongEnabled,
    tajweedEnabled = tajweedEnabled,
    rewayahHighlightsEnabled = rewayahHighlightsEnabled,
    allahNameHighlightColorKey = allahNameHighlightColor?.toKey(),
    keepScreenAwake = keepScreenAwake,
    arabicFontScale = arabicFontScale,
    translationFontScale = translationFontScale,
    playbackSpeed = playbackSpeed,
    hapticsEnabled = hapticsEnabled,
    analyticsConsent = analyticsConsent,
)

internal fun AllahNameHighlightColor.toKey(): String = when (this) {
    AllahNameHighlightColor.GOLD -> "gold"
    AllahNameHighlightColor.EMERALD -> "emerald"
    AllahNameHighlightColor.BLUE -> "blue"
    AllahNameHighlightColor.ROSE -> "rose"
}

internal fun String.toFfiAllahNameHighlightColor(): AllahNameHighlightColor? = when (trim().lowercase()) {
    "gold" -> AllahNameHighlightColor.GOLD
    "emerald" -> AllahNameHighlightColor.EMERALD
    "blue" -> AllahNameHighlightColor.BLUE
    "rose" -> AllahNameHighlightColor.ROSE
    else -> null
}
