package com.bayaan.nativeapp.core

import android.app.ActivityManager
import android.content.Context
import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.BayaanEngineObserver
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
import com.bayaan.core.ffi.FfiDivisionMarkerKind
import com.bayaan.core.ffi.FfiDownloadPackKind
import com.bayaan.core.ffi.FfiDownloadStatus
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiEntryAyahRange
import com.bayaan.core.ffi.FfiFavoriteSurah
import com.bayaan.core.ffi.FfiIrabBookPassages
import com.bayaan.core.ffi.FfiLanguageConfig
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiLocalTimestampsStatus
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiMushafTapHit
import com.bayaan.core.ffi.FfiNavigationCommand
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
import com.bayaan.core.ffi.FfiTranslationParam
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
import com.bayaan.core.ffi.analyzeTextTajweedSpans as ffiAnalyzeTextTajweedSpans
import com.bayaan.core.ffi.coreVersion as ffiCoreVersion
import com.bayaan.core.ffi.findTextAllahNameSpans as ffiFindTextAllahNameSpans
import com.bayaan.core.ffi.patchQcfFontVariant as ffiPatchQcfFontVariant
import com.bayaan.core.ffi.validateMushafPage as ffiValidateMushafPage
import com.bayaan.core.ffi.wordAudioUrl as ffiWordAudioUrl
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.core.models.BayaanException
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
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.VerseTafseer
import com.bayaan.nativeapp.core.model.VerseTimestampHit
import com.bayaan.nativeapp.core.model.VerseTranslation
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.core.model.WordStudySource
import java.io.Closeable
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Concrete Android runtime implementation of [BayaanNativeEngine] calling directly into
 * the compiled Rust UniFFI [BayaanEngine] (`libbayaan_ffi.so`).
 *
 * Lifecycle & cold-boot architecture:
 * - **Phase 1 (Non-Blocking Cold Launch):** [openFast] opens ONLY `UserDb` (WAL mode) and
 *   embedded `en`/`ar` `LocaleStore` in `< 15 ms` without blocking UI startup.
 * - **Observer Binding:** Registers a weak-forwarding [BayaanEngineObserver] via `setObserver`
 *   emitting typed [FfiEngineEvent] push notifications onto [engineEvents]. Always detaches
 *   via `clearObserver()` before closing so Rust drops its `Arc` handle immediately.
 * - **Phase 2 (Background Hydration):** [hydrateBackground] / [reloadAssetsDir] open Mushaf,
 *   fonts, QCF pages JSON, locales, timestamps, reciters, adhkar, search, study DBs, and
 *   bundled translations/tafaseer off-main with cooperative [FfiCancellationToken] support.
 */
class UniFfiBayaanNativeEngine(
    initialEngine: BayaanEngine,
    private val assetsRootDir: File? = null,
) : BayaanNativeEngine, NativeUserDataStore by UniFfiUserDataStore(initialEngine), Closeable {

    val engine: BayaanEngine = initialEngine

    private val reloadLock = Any()
    private val closed = AtomicBoolean(false)

    private val _engineEvents = MutableSharedFlow<FfiEngineEvent>(
        extraBufferCapacity = 64,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    override val engineEvents: SharedFlow<FfiEngineEvent> = _engineEvents.asSharedFlow()

    private val _isHydrated = MutableStateFlow(runCatching { engine.isHydrated() }.getOrDefault(false))
    override val isHydrated: StateFlow<Boolean> = _isHydrated.asStateFlow()

    /**
     * Weak-forwarding observer registered into Rust via `setObserver` so cross-language handles
     * never retain [UniFfiBayaanNativeEngine] beyond [close].
     */
    private val observerBridge = WeakEngineObserver(WeakReference(this))

    init {
        runCatching { engine.setObserver(observerBridge) }
            .onFailure { err -> Log.w(TAG, "Failed to register BayaanEngineObserver", err) }
    }

    internal fun dispatchEngineEvent(event: FfiEngineEvent) {
        if (event is FfiEngineEvent.AssetsHydrated) {
            _isHydrated.value = true
        }
        _engineEvents.tryEmit(event)
    }

    // ── Phased Hydration & Observer Lifecycle ─────────────────────────────────

    /**
     * Executes Phase 2 background hydration off the main thread, emitting
     * [FfiEngineEvent.AssetsHydrated] upon completion.
     */
    override fun hydrateBackground(cancel: FfiCancellationToken?): FfiAssetLoadReport {
        val report = engine.hydrateBackground(cancel)
        _isHydrated.value = engine.isHydrated()
        return report
    }

    override fun assetStatus(): FfiAssetLoadReport = engine.assetStatus()

    /**
     * Hot-reloads newly extracted or downloaded databases, catalogs, and fonts inside
     * `filesDir/bayaan_data/` in-place via Rust `BayaanEngine.reloadAssetsDir` (preserving
     * live `UserDb`, `DownloadCoordinator`, `UnifiedAudioState`, and registered observer).
     */
    override fun reloadAssetsDir(cancel: FfiCancellationToken?): FfiAssetLoadReport? {
        val dataRoot = assetsRootDir ?: return null
        if (!dataRoot.isDirectory) return null
        return synchronized(reloadLock) {
            val report = engine.reloadAssetsDir(dataRoot.absolutePath, cancel)
            _isHydrated.value = engine.isHydrated()
            Log.i(
                TAG,
                "Hot-reloaded Rust BayaanEngine assets (mushaf=${report.mushafLoaded}, " +
                    "fonts=${report.fontsLoadedCount}, adhkar=${report.adhkarLoaded}, " +
                    "reciters=${report.recitersLoaded})",
            )
            report
        }
    }

    override fun reloadEngine(): Boolean =
        runCatching { reloadAssetsDir(null) != null }.getOrDefault(false)

    /** Detaches the Rust observer immediately to release cross-language references. */
    fun clearObserver() {
        runCatching { engine.clearObserver() }
    }

    // ── Canonical Settings, 14 Reading Themes & What's New ────────────────────

    override fun getAppSettings(): FfiAppSettingsSnapshot = engine.getAppSettings()

    override fun updateAppSettings(patch: FfiAppSettingsPatch): FfiAppSettingsSnapshot =
        engine.updateAppSettings(patch)

    override fun getReadingThemes(): List<ReadingThemeDef> = engine.getReadingThemes()

    override fun whatsNewShouldShow(currentVersion: String): Boolean =
        engine.whatsNewShouldShow(currentVersion)

    override fun whatsNewMarkSeen(version: String) {
        engine.whatsNewMarkSeen(version)
    }

    override fun coreVersion(): String = ffiCoreVersion()

    override fun storageProtectedCacheExclusions(): List<String> =
        engine.storageProtectedCacheExclusions()

    // ── Quran Catalog, Rewayat & Navigation ───────────────────────────────────

    override fun getSurahs(): List<SurahMeta> =
        engine.surahs().map { it.toAppModel() }

    override fun getSurah(surahId: Int): SurahMeta? =
        if (surahId !in 1..TOTAL_SURAHS) {
            null
        } else {
            runCatching { engine.surah(surahId.toUShort()).toAppModel() }.getOrNull()
        }

    override fun searchSurahs(query: String): List<SurahMeta> =
        runCatching {
            engine.searchSurahs(query, null, null).mapNotNull { getSurah(it.surahId.toInt()) }
        }.onFailure { err -> Log.w(TAG, "searchSurahs failed", err) }
            .getOrDefault(emptyList())

    override fun rankReciterIds(query: String): List<String> =
        runCatching { engine.rankReciters(query, null, null).map { it.reciterId } }
            .onFailure { err -> Log.w(TAG, "rankReciters failed", err) }
            .getOrDefault(emptyList())

    override fun getPageForVerse(verseKey: VerseKey, script: MushafScript): Int =
        engine.pageForVerse(script.toFfi(), verseKey.toFfi()).toInt()

    override fun getPageForJuz(juzNumber: Int, script: MushafScript): Int =
        engine.pageForJuz(juzNumber.coerceIn(1, 30).toUByte(), script.toFfi()).toInt()

    override fun getSupportedRewayat(): List<RewayahId> =
        engine.rewayat().map { it.id.toAppModel() }

    override fun isValidMushafPage(script: MushafScript, pageNumber: Int): Boolean {
        if (pageNumber !in 1..TOTAL_MUSHAF_PAGES) return false
        return try {
            ffiValidateMushafPage(script.toFfi(), pageNumber.toUShort())
            true
        } catch (_: BayaanException) {
            false
        }
    }

    override fun parseSearchJump(rawQuery: String, script: MushafScript): SearchJumpTarget? {
        val cmd = engine.parseNavigationCommand(rawQuery, script.toFfi()) ?: return null
        return when (cmd) {
            is FfiNavigationCommand.Page -> SearchJumpTarget.Page(cmd.page.toInt())
            is FfiNavigationCommand.Verse -> {
                val vk = cmd.verseKey.toAppModel()
                val page = getPageForVerse(vk, script)
                SearchJumpTarget.Verse(vk, page)
            }
            is FfiNavigationCommand.Surah -> {
                val meta = getSurah(cmd.surah.toInt())
                meta?.let { SearchJumpTarget.Surah(it) }
            }
            is FfiNavigationCommand.Juz -> {
                val juz = cmd.juz.toInt()
                val page = getPageForJuz(juz, script)
                SearchJumpTarget.Juz(juz, page)
            }
            is FfiNavigationCommand.Hizb -> {
                val hizb = cmd.hizb.toInt().coerceIn(1, 60)
                val exactPage = resolveExactHizbStartPage(hizb, script)
                SearchJumpTarget.Page(exactPage)
            }
            is FfiNavigationCommand.AyahInCurrentSurah -> null
        }
    }

    private fun resolveExactHizbStartPage(hizb: Int, script: MushafScript): Int {
        val juz = ((hizb + 1) / 2).coerceIn(1, 30)
        val juzStart = getPageForJuz(juz, script).coerceIn(1, TOTAL_MUSHAF_PAGES)
        if (hizb % 2 == 1) return juzStart
        val upperBound = if (juz < 30) {
            getPageForJuz(juz + 1, script).coerceIn(juzStart, TOTAL_MUSHAF_PAGES)
        } else {
            TOTAL_MUSHAF_PAGES
        }
        // The page that carries the hizb's marker; a page's own hizb number is that of its first verse.
        for (page in juzStart..upperBound) {
            val decorations = getPageDecorations(
                script = script,
                rewayah = RewayahId.HAFS,
                pageNumber = page,
                numbering = NumberingSystem.LATN,
            ) ?: break
            val startsHere = decorations.divisionMarkers.any {
                it.kind == FfiDivisionMarkerKind.HIZB && it.hizbNumber.toInt() == hizb
            }
            if (startsHere) return page
        }
        return ((juzStart + upperBound) / 2).coerceIn(1, TOTAL_MUSHAF_PAGES)
    }

    // ── Mushaf Layout, Shaping, QCF V4, Overlays & Hit-Testing ────────────────

    override fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout? = optionalDbCall {
        engine.loadPage(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        ).toAppModel()
    }

    override fun shapeMushafPageForRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        fontSizePx: Float?,
        cancel: FfiCancellationToken?,
    ): FfiRendererShapedPageBundle? = optionalDbCall {
        engine.shapeMushafPageForRenderer(
            renderer = renderer.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            viewportWidth = viewportWidth,
            viewportHeight = viewportHeight,
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
            fontSizePx = fontSizePx,
            cancel = cancel,
        )
    }

    override fun resolveMushafRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ): FfiRendererResolution = engine.resolveMushafRenderer(renderer.toFfi(), rewayah.toFfi())

    override fun qcfGetPage(pageNumber: Int): FfiQcfPage? = optionalDbCall {
        engine.qcfGetPage(pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort())
    }

    override fun layoutQcfPageByNumber(
        pageNumber: Int,
        fontTtfBytes: ByteArray?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine> = optionalDbCall {
        engine.layoutQcfPageByNumber(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            fontTtfBytes = fontTtfBytes,
            contentWidth = contentWidth,
            contentHeight = contentHeight,
            contentMarginLeft = contentMarginLeft,
            paddingTop = paddingTop,
            baseLineHeight = baseLineHeight,
            centerOpeningPages = centerOpeningPages,
        )
    }.orEmpty()

    override fun layoutQcfPageFromFontFile(
        pageNumber: Int,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine> = optionalDbCall {
        engine.layoutQcfPageFromFontFile(
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            fontPath = fontPath,
            contentWidth = contentWidth,
            contentHeight = contentHeight,
            contentMarginLeft = contentMarginLeft,
            paddingTop = paddingTop,
            baseLineHeight = baseLineHeight,
            centerOpeningPages = centerOpeningPages,
        )
    }.orEmpty()

    override fun patchQcfFontVariant(ttfBytes: ByteArray, variant: String): ByteArray =
        ffiPatchQcfFontVariant(ttfBytes, variant)

    override fun hitTestQcfPage(pageNumber: Int, x: Float, y: Float): FfiQcfWordHit? =
        optionalDbCall {
            engine.hitTestQcfPage(
                pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
                x = x,
                y = y,
            )
        }

    override fun qcfRecordTypefaceLoaded(
        pageNumber: Int,
        variant: String,
        byteSize: Long,
    ): FfiQcfTypefaceInsertResult = engine.qcfRecordTypefaceLoaded(
        pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        variant = variant,
        byteSize = byteSize.coerceAtLeast(0L).toULong(),
    )

    override fun qcfFontPathForPage(documentsDir: String, pageNumber: Int): String =
        engine.qcfFontPathForPage(
            documentsDir = documentsDir,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        )

    override fun qcfSweepLegacyFonts(documentsDir: String): FfiQcfLegacyCleanupReport =
        engine.qcfSweepLegacyFonts(documentsDir)

    override fun planQcfPageDownload(documentsDir: String, pageNumber: Int): DownloadPlan =
        engine.planQcfPageDownload(
            documentsDir = documentsDir,
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        )

    override fun qcfCommitStagedFont(documentsDir: String, pageNumber: Int): String? =
        runCatching {
            engine.qcfCommitStagedFont(
                documentsDir = documentsDir,
                pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            )
        }.onFailure { err ->
            Log.w(TAG, "qcfCommitStagedFont failed for page=$pageNumber", err)
        }.getOrNull()

    override fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult? = optionalDbCall {
        engine.hitTestNormalized(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            normalizedX = normalizedX,
            normalizedY = normalizedY,
        )?.let { hit ->
            MushafHitResult(
                verseKey = hit.verseKey.toAppModel(),
                wordPosition = hit.position.toInt(),
                wordId = hit.wordId.toLong(),
                lineNumber = hit.lineNumber.toInt(),
            )
        }
    }

    override fun hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float,
    ): FfiMushafTapHit? = optionalDbCall {
        engine.hitTestDetailed(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            viewportWidth = viewportWidth,
            viewportHeight = viewportHeight,
            x = x,
            y = y,
        )
    }

    override fun selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        startWordId: Long,
        currentWordId: Long?,
    ): FfiVerseUnitSelection? = optionalDbCall {
        engine.selectVerseUnitsInRange(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            startWordId = startWordId.coerceAtLeast(0L).toUInt(),
            currentWordId = currentWordId?.coerceAtLeast(0L)?.toUInt(),
        )
    }

    override fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit> =
        optionalDbCall {
            engine.rewayahVerseUnitsForSurah(
                rewayah = rewayah.toFfi(),
                surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            )
        }.orEmpty()

    override fun getPageRewayahDiffs(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): FfiPageRewayahDiffs? = optionalDbCall {
        engine.getPageRewayahDiffs(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            pageNumber = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        )
    }

    override fun getPageAllahNameSpansColored(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        colorKey: String,
        darkMode: Boolean,
    ): List<FfiLineAllahNameSpans> = optionalDbCall {
        engine.getPageAllahNameSpansColored(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            colorKey = colorKey,
            darkMode = darkMode,
        )
    }.orEmpty()

    override fun getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Set<String> = optionalDbCall {
        engine.getPageAllahNameWordKeys(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        ).toSet()
    }.orEmpty()

    override fun getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): List<FfiPageThemeZebraEntry> = optionalDbCall {
        engine.getPageThemeZebraEntries(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        )
    }.orEmpty()

    override fun getPageDecorations(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        numbering: NumberingSystem,
    ): FfiPageDecorations? = optionalDbCall {
        engine.getPageDecorationsForRewayah(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            numbering = numbering.toFfi(),
        )
    }

    override fun getPageSpread(script: MushafScript, pageNumber: Int): FfiPageSpread =
        engine.getPageSpread(
            script = script.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        )

    override fun getPageBounds(script: MushafScript, pageNumber: Int): FfiPageBounds? =
        optionalDbCall {
            engine.pageBounds(
                script = script.toFfi(),
                page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            )
        }

    override fun getRewayahBasmalaText(rewayah: RewayahId, surah: Int?): String =
        optionalDbCall {
            engine.getRewayahBasmalaText(
                rewayah = rewayah.toFfi(),
                surah = surah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
            )
        }.orEmpty()

    override fun getRewayahMeta(rewayah: RewayahId): FfiRewayahMeta =
        engine.rewayahMeta(rewayah.toFfi())

    override fun getAllRewayahMeta(): List<FfiRewayahMeta> = engine.rewayat()

    override fun getVerseHighlightPalette(): List<FfiVerseHighlightColorSpec> =
        engine.verseHighlightPalette()

    override fun getAllahNameHighlightOptions(): List<FfiAllahNameHighlightOption> =
        engine.allahNameHighlightOptions()

    override fun getTajweedRuleDefinitions(): List<FfiTajweedRuleMeta> =
        engine.tajweedRuleDefinitions()

    override fun getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        numbering: NumberingSystem,
    ): FfiReadingPageProjection? = optionalDbCall {
        engine.getVerseByVersePageForRewayah(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            page = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
            numbering = numbering.toFfi(),
        )
    }

    override fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String =
        optionalDbCall {
            engine.getVerseArabicText(rewayah.toFfi(), verseKey.toFfi())
        }.orEmpty()

    override fun getVerseTransliteration(verseKey: VerseKey): String =
        optionalDbCall {
            engine.getVerseTransliteration(verseKey.toFfi())
        }.orEmpty()

    override fun getVerseTransliterationMarkup(verseKey: VerseKey): String =
        optionalDbCall {
            engine.getVerseTransliterationMarkup(verseKey.toFfi())
        }.orEmpty()

    override fun prefetchMushafPages(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): List<Int> = optionalDbCall {
        engine.prefetchPages(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            currentPage = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        ).map { it.toInt() }
    }.orEmpty()

    override fun prefetchMushafNeighbors(
        script: MushafScript,
        rewayah: RewayahId,
        currentPage: Int,
    ): Int = optionalDbCall {
        engine.prefetchMushafNeighbors(
            script = script.toFfi(),
            rewayah = rewayah.toFfi(),
            currentPage = currentPage.coerceIn(1, TOTAL_MUSHAF_PAGES).toUShort(),
        ).toInt()
    } ?: 0

    override fun trimMushafCache(trimLevel: Int) {
        runCatching { engine.onMemoryPressure() }
    }

    // ── Search & 11 Study APIs ────────────────────────────────────────────────

    override fun searchQuran(
        query: String,
        limit: Int,
        offset: Int,
        cancel: FfiCancellationToken?,
    ): List<SearchHit>? = optionalDbCall {
        engine.searchQuranText(
            text = query,
            limit = limit.coerceAtLeast(1).toUInt(),
            offset = offset.coerceAtLeast(0).toUInt(),
            cancel = cancel,
        ).map { it.toAppModel() }
    }

    override fun getSearchHistory(scope: String): List<String> =
        runCatching { engine.searchHistoryList(scope) }.getOrDefault(emptyList())

    override fun pushSearchHistory(scope: String, query: String): List<String> =
        runCatching { engine.searchHistoryPush(scope, query) }.getOrDefault(emptyList())

    override fun clearSearchHistory(scope: String) {
        runCatching { engine.searchHistoryClear(scope) }
    }

    override fun getWbwWords(verseKey: VerseKey, language: LanguageCode?): List<WbwWord>? =
        optionalDbCall {
            engine.wbwForVerse(verseKey.toFfi(), language?.toFfi()).map { it.toAppModel() }
        }

    override fun wordAudioUrl(surah: Int, ayah: Int, wordPosition: Int): String =
        ffiWordAudioUrl(
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            ayah = ayah.coerceAtLeast(1).toUShort(),
            wordPosition = wordPosition.coerceAtLeast(1).toUShort(),
        )

    override fun getWordStudy(verseKey: VerseKey): WordStudyBundle? {
        val ffiKey = verseKey.toFfi()
        val irabWords = optionalDbCall { engine.irabForVerse(ffiKey).map { it.toAppModel() } }
        val irabPassages = optionalDbCall { engine.irabPassagesForVerse(ffiKey).map { it.toAppModel() } }
        val gharibEntries = optionalDbCall { engine.gharibForVerse(ffiKey).map { it.toAppModel() } }
        val rasmNotes = optionalDbCall { engine.rasmForVerse(ffiKey).map { it.toAppModel() } }

        if (irabWords == null && irabPassages == null && gharibEntries == null && rasmNotes == null) {
            return null
        }
        val combinedSources = (gharibSources() + rasmSources()).distinctBy { it.id }
        return WordStudyBundle(
            verseKey = verseKey,
            irabWords = irabWords.orEmpty(),
            irabPassages = irabPassages.orEmpty(),
            gharibEntries = gharibEntries.orEmpty(),
            rasmNotes = rasmNotes.orEmpty(),
            sources = combinedSources,
        )
    }

    override fun irabForVerse(verseKey: VerseKey): List<IrabWord> =
        optionalDbCall { engine.irabForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun irabPassagesForVerse(verseKey: VerseKey): List<IrabPassage> =
        optionalDbCall { engine.irabPassagesForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun irabBookPassagesForVerses(verseKeys: List<VerseKey>): List<FfiIrabBookPassages> =
        optionalDbCall { engine.irabBookPassagesForVerses(verseKeys.map { it.toFfi() }) }.orEmpty()

    override fun getWordStudyWordsTab(
        verseKey: VerseKey,
        language: LanguageCode?,
    ): FfiWordStudyWordsTab? = optionalDbCall {
        engine.getWordStudyWordsTab(verseKey.toFfi(), language?.toFfi())
    }

    override fun getWordStudyBooksTab(verseKeys: List<VerseKey>): FfiWordStudyBooksTab? =
        optionalDbCall {
            engine.getWordStudyBooksTab(verseKeys.map { it.toFfi() })
        }

    override fun gharibForVerse(verseKey: VerseKey): List<GharibEntry> =
        optionalDbCall { engine.gharibForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun gharibSources(): List<WordStudySource> =
        optionalDbCall { engine.gharibSources().map { it.toAppModel() } }.orEmpty()

    override fun rasmForVerse(verseKey: VerseKey): List<RasmNote> =
        optionalDbCall { engine.rasmForVerse(verseKey.toFfi()).map { it.toAppModel() } }.orEmpty()

    override fun rasmSources(): List<WordStudySource> =
        optionalDbCall { engine.rasmSources().map { it.toAppModel() } }.orEmpty()

    override fun getSimilarVerses(verseKey: VerseKey): List<SimilarVerseGroup>? =
        optionalDbCall {
            engine.similarVerses(verseKey.toFfi()).map { it.toAppModel() }
        }

    override fun studySimilarVerses(verseKey: VerseKey, minScore: Int): List<SimilarVerseMatch> =
        optionalDbCall {
            engine.studySimilarVerses(
                verseKey = verseKey.toFfi(),
                minScore = minScore.coerceIn(0, 100).toUShort(),
            ).map { it.toAppModel() }
        }.orEmpty()

    override fun studyHasSimilarVerses(verseKey: VerseKey): Boolean =
        optionalDbCall { engine.studyHasSimilarVerses(verseKey.toFfi()) } ?: false

    override fun studySharedPhrases(verseKey: VerseKey): List<FfiSharedPhraseGroup> =
        optionalDbCall { engine.studySharedPhrases(verseKey.toFfi()) }.orEmpty()

    override fun studyHasSharedPhrases(verseKey: VerseKey): Boolean =
        optionalDbCall { engine.studyHasSharedPhrases(verseKey.toFfi()) } ?: false

    override fun getThemesForVerse(verseKey: VerseKey): List<String>? =
        optionalDbCall {
            engine.themesForVerse(verseKey.toFfi()).map { it.theme }
        }

    override fun themesForVerse(verseKey: VerseKey): List<FfiAyahTheme> =
        optionalDbCall { engine.themesForVerse(verseKey.toFfi()) }.orEmpty()

    override fun themesForSurah(surah: Int): List<FfiAyahTheme> =
        optionalDbCall {
            engine.themesForSurah(surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun mushafVerseReadings(verseKey: VerseKey): List<FfiWordReadingSlot> =
        optionalDbCall { engine.mushafVerseReadings(verseKey.toFfi()) }.orEmpty()

    override fun mushafWordReadings(
        verseKey: VerseKey,
        wordPosition: Int,
    ): FfiWordReadingSlot? = optionalDbCall {
        engine.mushafWordReadings(
            verseKey = verseKey.toFfi(),
            position = wordPosition.coerceAtLeast(1).toUShort(),
        )
    }

    override fun searchRootById(rootId: Int, lemmaId: Int?): FfiRootSearchHits? = optionalDbCall {
        engine.searchRootById(
            rootId = rootId.coerceAtLeast(0).toUInt(),
            lemmaId = lemmaId?.coerceAtLeast(0)?.toUInt(),
        )
    }

    override fun searchRoot(rootText: String): FfiRootSearchHits? = optionalDbCall {
        engine.searchRoot(rootText)
    }

    override fun searchAllRoots(): List<FfiQuranRoot> =
        optionalDbCall { engine.searchAllRoots() }.orEmpty()

    override fun analyzeTextTajweedSpans(text: String, darkMode: Boolean): List<FfiTajweedSpan> =
        ffiAnalyzeTextTajweedSpans(text, darkMode)

    override fun getVerseTajweedSpans(
        verseKey: VerseKey,
        text: String,
        darkMode: Boolean,
    ): List<FfiTajweedSpan> = optionalDbCall {
        engine.getVerseTajweedSpans(verseKey.toFfi(), text, darkMode)
    } ?: ffiAnalyzeTextTajweedSpans(text, darkMode)

    override fun findTextAllahNameSpans(text: String): List<FfiAllahNameSpan> =
        ffiFindTextAllahNameSpans(text)

    override fun audioPlayWord(
        verseKey: VerseKey,
        wordPosition: Int,
        urlOverride: String?,
    ): FfiUnifiedAudioTransition = engine.audioPlayWord(
        verseKey = verseKey.toFfi(),
        position = wordPosition.coerceAtLeast(1).toUShort(),
        urlOverride = urlOverride,
    )

    // ── Content Engine: Translations, Tafaseer, Adhkar & 224+ Reciters ────────

    override fun getAvailableTranslations(): List<TranslationEdition> =
        runCatching {
            engine.listTranslationCatalog(null)
                .filter { it.installState != FfiEditionInstallState.AVAILABLE }
                .map { it.toAppModel() }
        }.getOrDefault(emptyList())

    override fun getAvailableTafaseer(): List<TafseerEdition> =
        runCatching {
            engine.listTafseerCatalog(null)
                .filter { it.installState != FfiEditionInstallState.AVAILABLE }
                .map { it.toAppModel() }
        }.getOrDefault(emptyList())

    override fun listInstalledEditionIds(): Set<String> {
        val out = linkedSetOf<String>()
        runCatching { engine.listTranslationCatalog(null) }.getOrNull().orEmpty()
            .filter { it.installState == FfiEditionInstallState.BUNDLED || it.installState == FfiEditionInstallState.INSTALLED }
            .mapTo(out) { it.identifier }
        runCatching { engine.listTafseerCatalog(null) }.getOrNull().orEmpty()
            .filter { it.installState == FfiEditionInstallState.BUNDLED || it.installState == FfiEditionInstallState.INSTALLED }
            .mapTo(out) { it.identifier }
        return out
    }

    override fun isTafseerEditionId(identifier: String): Boolean {
        val tafaseer = runCatching { engine.listTafseerCatalog(null) }.getOrNull()
        if (!tafaseer.isNullOrEmpty()) {
            return tafaseer.any { it.identifier == identifier }
        }
        return identifier.isNotEmpty() && identifier.all { it.isDigit() }
    }

    override fun deleteDownloadedEdition(identifier: String): Boolean {
        val deletedTranslation = runCatching { engine.deleteDownloadedTranslation(identifier) }
            .onFailure { err -> Log.w(TAG, "deleteDownloadedTranslation failed for '$identifier'", err) }
            .getOrDefault(false)
        val deletedTafseer = runCatching { engine.deleteDownloadedTafseer(identifier) }
            .onFailure { err -> Log.w(TAG, "deleteDownloadedTafseer failed for '$identifier'", err) }
            .getOrDefault(false)
        return deletedTranslation || deletedTafseer
    }

    override fun getVerseTranslation(verseKey: VerseKey, editionId: String): VerseTranslation? =
        optionalDbCall {
            engine.getVerseTranslations(
                surah = verseKey.surah.toUShort(),
                ayah = verseKey.ayah.toUShort(),
                editionIds = listOf(editionId),
            ).firstOrNull()?.toAppModel()
        }

    override fun getVerseTafseer(verseKey: VerseKey, editionId: String): VerseTafseer? =
        optionalDbCall {
            engine.getVerseTafaseer(
                surah = verseKey.surah.toUShort(),
                ayah = verseKey.ayah.toUShort(),
                editionIds = listOf(editionId),
            ).firstOrNull()?.toAppModel(verseKey)
        }

    override fun getVerseTranslationsRaw(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTranslation> = optionalDbCall {
        engine.getVerseTranslations(
            surah = verseKey.surah.toUShort(),
            ayah = verseKey.ayah.toUShort(),
            editionIds = editionIds,
        )
    }.orEmpty()

    override fun getVerseTafaseerRaw(
        verseKey: VerseKey,
        editionIds: List<String>,
    ): List<FfiVerseTafseer> = optionalDbCall {
        engine.getVerseTafaseer(
            surah = verseKey.surah.toUShort(),
            ayah = verseKey.ayah.toUShort(),
            editionIds = editionIds,
        )
    }.orEmpty()

    override fun getAdhkarCategories(): List<AdhkarCategory> =
        optionalDbCall {
            engine.listAdhkarSuperCategories().map { it.toAppModel() }
        }.orEmpty()

    override fun getDhikrItems(categoryId: String): List<DhikrItem> =
        optionalDbCall {
            val bundle = engine.getAdhkarForSuperCategory(categoryId)
            bundle.categoryGroups.flatMap { group -> group.adhkar.map { it.toAppModel() } }
        }.orEmpty()

    override fun getReciters(): List<Reciter> =
        optionalDbCall {
            engine.searchReciters(
                query = null,
                rewayahFilter = null,
                styleFilter = null,
                favoritesOnly = false,
            ).map { it.toAppModel() }
        }.orEmpty()

    override fun getReciter(reciterId: String): Reciter? =
        optionalDbCall {
            engine.getReciter(reciterId)?.toAppModel()
        }

    override fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surahId: Int): String? =
        runCatching {
            engine.buildSurahAudioUrl(
                reciterId = reciterId,
                rewayahId = rewayahId,
                surah = surahId.coerceIn(1, TOTAL_SURAHS).toUShort(),
            )
        }.getOrNull()

    override fun resolveLocalSurahPath(
        reciterId: String,
        rewayatId: String?,
        surahId: Int,
        documentsDir: File,
    ): String? =
        findDownloadedSurahFile(engine, documentsDir, reciterId, rewayatId, surahId)?.absolutePath

    override fun getDownloadedTracks(): List<AudioTrack> = runCatching {
        engine.listDownloadPacks(FfiDownloadPackKind.AUDIO_SURAH, FfiDownloadStatus.COMPLETED)
            .mapNotNull { pack ->
                val localPath = pack.localPath?.takeIf { File(it).isFile } ?: return@mapNotNull null
                AudioTrack(
                    id = pack.packId,
                    source = AudioSourceKind.MAIN,
                    title = pack.packId,
                    subtitle = "",
                    artist = "",
                    url = localPath,
                    localPath = localPath,
                )
            }
    }.getOrDefault(emptyList())

    // ── Follow-Along Timestamps & Deterministic Audio Coordinator ─────────────

    override fun verseAtPositionMs(
        surahId: Int,
        reciterId: String,
        positionMs: Long,
    ): VerseTimestampHit? = optionalDbCall {
        engine.verseAtPositionMs(
            reciterId = reciterId,
            surah = surahId.coerceIn(1, TOTAL_SURAHS).toUShort(),
            positionMs = positionMs.coerceAtLeast(0L).toULong(),
        )?.let { timing ->
            VerseTimestampHit(
                verseKey = timing.verseKey.toAppModel(),
                wordPosition = null,
                startMs = timing.timestampFromMs.toLong(),
                endMs = timing.timestampToMs.toLong(),
            )
        }
    }

    override fun applyAudioCommand(command: AudioCommand): AudioTransition? {
        val ffiCommand = command.toFfiOrNull() ?: return null
        return runCatching { engine.audioDispatch(ffiCommand).toAppModel() }.getOrNull()
    }

    override fun audioState(): PlaybackState =
        engine.audioState().toAppModel()

    override fun syncAudioPositionMs(source: AudioSourceKind, positionMs: Long) {
        runCatching {
            engine.audioSyncPositionMs(source.toFfi(), positionMs.coerceAtLeast(0L).toULong())
        }
    }

    override fun audioUnifiedSnapshot(): FfiUnifiedAudioTransition = engine.audioUnifiedSnapshot()

    override fun audioUnifiedDispatch(command: AudioCommand): FfiUnifiedAudioTransition {
        val coreCommand = command.toFfiOrNull()
        if (coreCommand != null) {
            return engine.audioUnifiedDispatch(coreCommand)
        }
        return when (command) {
            is AudioCommand.SelectQueueIndex -> audioQueueJumpTo(
                source = activeQueueSource(),
                index = command.index,
                autoPlay = true,
            )
            is AudioCommand.RemoveQueueItem -> audioQueueRemove(
                source = activeQueueSource(),
                index = command.index,
            )
            is AudioCommand.MoveQueueItem -> audioQueueReorder(
                source = activeQueueSource(),
                fromIndex = command.fromIndex,
                toIndex = command.toIndex,
            )
            is AudioCommand.AddToQueue -> audioQueueAdd(command.source, command.tracks)
            is AudioCommand.PlayNext -> audioQueuePlayNext(command.source, command.track)
            is AudioCommand.ClearQueue -> audioQueueClear(command.source)
            is AudioCommand.ClearUpNext -> audioQueueClearUpNext(command.source)
            is AudioCommand.ShuffleQueue -> audioQueueShuffle(
                source = command.source,
                seed = command.seed ?: System.nanoTime(),
            )
            is AudioCommand.ShuffleUpNext -> audioQueueShuffleUpNext(
                source = command.source,
                seed = command.seed ?: System.nanoTime(),
            )
            is AudioCommand.UnshuffleQueue -> audioQueueUnshuffle(command.source)
            AudioCommand.CycleRepeatMode -> audioCycleRepeatMode()
            is AudioCommand.StartAdhkarSession -> audioUnifiedStartAdhkarSession(
                categoryId = command.categoryId,
                categoryTitle = command.categoryTitle,
                items = command.items,
                startIndex = command.startIndex,
                autoPlay = command.autoPlay,
            )
            is AudioCommand.StartMushafPlayback -> mushafPlayerStart(command.request)
            // Resolved into a StartMushafPlayback request by the playback controller.
            is AudioCommand.PlayMushafFromVerse -> audioUnifiedSnapshot()
            AudioCommand.MushafNextVerse -> mushafPlayerNextVerse()
            AudioCommand.MushafPreviousVerse -> mushafPlayerPreviousVerse()
            AudioCommand.MushafPause -> mushafPlayerPause()
            AudioCommand.MushafResume -> mushafPlayerResume()
            AudioCommand.MushafStop -> mushafPlayerStop()
            is AudioCommand.MushafSetRate -> mushafPlayerSetRate(command.rate)
            is AudioCommand.MushafSetRepeatCounts -> mushafPlayerSetRepeatCounts(
                verseRepeat = command.verseRepeat,
                rangeRepeat = command.rangeRepeat,
            )
            is AudioCommand.MushafSetRange -> mushafPlayerSetRange(
                rangeStartSurah = command.start?.surah,
                rangeStartAyah = command.start?.ayah,
                rangeEndSurah = command.end?.surah,
                rangeEndAyah = command.end?.ayah,
            )
            is AudioCommand.PlayWord -> audioPlayWord(
                verseKey = command.verseKey,
                wordPosition = command.wordPosition,
                urlOverride = command.urlOverride,
            )
            AudioCommand.StopWord -> audioStopWord()
            is AudioCommand.StartRepeatStudio -> audioRepeatStudioStart(command.request)
            AudioCommand.StopRepeatStudio -> audioRepeatStudioStop()
            is AudioCommand.SetAmbient -> {
                val targetSound = command.sound
                if (targetSound == null) {
                    audioStopAllAmbient()
                } else {
                    val targetFfi = targetSound.toFfi()
                    // Enforce single-sound parity in Rust UnifiedAudioState so switching sounds
                    // never leaves an older ambient track marked playing in Rust.
                    val currentTracks = engine.audioUnifiedSnapshot().ambientMixer.tracks
                    for (track in currentTracks) {
                        if (track.soundId != targetFfi && (track.enabled || track.playing)) {
                            engine.audioSetAmbient(track.soundId, track.volume, false)
                        }
                    }
                    audioSetAmbient(
                        soundId = targetFfi,
                        volume = command.volume,
                        enabled = command.enabled,
                    )
                }
            }
            AudioCommand.StopAllAmbient -> audioStopAllAmbient()
            is AudioCommand.SetSleepTimer -> {
                val mode: FfiSleepTimerMode? = when {
                    command.stopAtEndOfSurah -> FfiSleepTimerMode.EndOfSurah
                    command.durationMs != null && command.durationMs > 0L -> {
                        val minutes = ((command.durationMs + 59_999L) / 60_000L)
                            .coerceIn(1L, 720L)
                            .toUInt()
                        FfiSleepTimerMode.Minutes(minutes)
                    }
                    else -> null
                }
                audioSetSleepTimer(mode)
            }
            is AudioCommand.SetCarMode -> audioSetCarMode(command.enabled)
            else -> engine.audioUnifiedSnapshot()
        }
    }

    private fun activeQueueSource(): AudioSourceKind =
        when (engine.audioState().activeSource) {
            FfiAudioSourceKind.MUSHAF -> AudioSourceKind.MUSHAF
            else -> AudioSourceKind.MAIN
        }

    override fun audioUnifiedLoadQueue(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedLoadQueue(
        source = source.toFfi(),
        tracks = tracks.map { it.toFfi() },
        startIndex = startIndex.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioUnifiedStartAdhkarSession(
        categoryId: String,
        categoryTitle: String,
        items: List<FfiAdhkarItemSpec>,
        startIndex: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedStartAdhkarSession(
        categoryId = categoryId,
        categoryTitle = categoryTitle,
        items = items,
        startIndex = startIndex.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioUnifiedOnTrackReady(
        source: AudioSourceKind,
        durationMs: Long,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnTrackReady(
        source = source.toFfi(),
        durationMs = durationMs.coerceAtLeast(0L).toULong(),
    )

    override fun audioUnifiedOnBuffering(
        source: AudioSourceKind,
        buffering: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnBuffering(
        source = source.toFfi(),
        buffering = buffering,
    )

    override fun audioUnifiedOnExternalPause(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioUnifiedOnExternalPause(source.toFfi())

    override fun audioUnifiedOnTrackEnded(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioUnifiedOnTrackEnded(source.toFfi())

    override fun audioUnifiedOnLoadFailed(
        source: AudioSourceKind,
        errorMessage: String,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedOnLoadFailed(
        source = source.toFfi(),
        errorMessage = errorMessage,
    )

    override fun audioUnifiedSyncPositionMs(
        source: AudioSourceKind,
        positionMs: Long,
    ): FfiUnifiedAudioTransition = engine.audioUnifiedSyncPositionMs(
        source = source.toFfi(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun setMicActive(active: Boolean): FfiUnifiedAudioTransition = engine.setMicActive(active)

    override fun audioOnWordEnded(): FfiUnifiedAudioTransition = engine.audioOnWordEnded()

    override fun audioStopWord(): FfiUnifiedAudioTransition = engine.audioStopWord()

    // ── Queue & Repeat Operations ─────────────────────────────────────────────

    override fun audioQueueSnapshot(source: AudioSourceKind): FfiAudioQueueSnapshot =
        engine.audioQueueSnapshot(source.toFfi())

    override fun audioQueueAdd(
        source: AudioSourceKind,
        tracks: List<AudioTrack>,
    ): FfiUnifiedAudioTransition = engine.audioQueueAdd(
        source = source.toFfi(),
        tracks = tracks.map { it.toFfi() },
    )

    override fun audioQueuePlayNext(
        source: AudioSourceKind,
        track: AudioTrack,
    ): FfiUnifiedAudioTransition = engine.audioQueuePlayNext(
        source = source.toFfi(),
        track = track.toFfi(),
    )

    override fun audioQueueJumpTo(
        source: AudioSourceKind,
        index: Int,
        autoPlay: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioQueueJumpTo(
        source = source.toFfi(),
        index = index.coerceAtLeast(0).toUInt(),
        autoPlay = autoPlay,
    )

    override fun audioQueueRemove(source: AudioSourceKind, index: Int): FfiUnifiedAudioTransition =
        engine.audioQueueRemove(source.toFfi(), index.coerceAtLeast(0).toUInt())

    override fun audioQueueReorder(
        source: AudioSourceKind,
        fromIndex: Int,
        toIndex: Int,
    ): FfiUnifiedAudioTransition = engine.audioQueueReorder(
        source = source.toFfi(),
        fromIndex = fromIndex.coerceAtLeast(0).toUInt(),
        toIndex = toIndex.coerceAtLeast(0).toUInt(),
    )

    override fun audioQueueClear(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueClear(source.toFfi())

    override fun audioQueueClearUpNext(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueClearUpNext(source.toFfi())

    override fun audioQueueShuffle(source: AudioSourceKind, seed: Long): FfiUnifiedAudioTransition =
        engine.audioQueueShuffle(source.toFfi(), seed.toULong())

    override fun audioQueueShuffleUpNext(
        source: AudioSourceKind,
        seed: Long,
    ): FfiUnifiedAudioTransition = engine.audioQueueShuffleUpNext(source.toFfi(), seed.toULong())

    override fun audioQueueUnshuffle(source: AudioSourceKind): FfiUnifiedAudioTransition =
        engine.audioQueueUnshuffle(source.toFfi())

    override fun audioCycleRepeatMode(): FfiUnifiedAudioTransition = engine.audioCycleRepeatMode()

    override fun audioSetVerseRepeatRange(
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remainingRepeats: Int,
    ): FfiUnifiedAudioTransition = engine.audioSetVerseRepeatRange(
        source = source.toFfi(),
        start = start.toFfi(),
        end = end.toFfi(),
        remainingRepeats = remainingRepeats.coerceAtLeast(0).toUInt(),
    )

    // ── Ambient, Sleep Timer, Speed, Car Mode & Rewayah Notices ───────────────

    override fun audioSetAmbient(
        soundId: FfiAmbientSoundId,
        volume: Float,
        enabled: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioSetAmbient(
        soundId = soundId,
        volume = volume.coerceIn(0f, 1f),
        enabled = enabled,
    )

    override fun audioStopAllAmbient(): FfiUnifiedAudioTransition = engine.audioStopAllAmbient()

    override fun audioSetSleepTimer(mode: FfiSleepTimerMode?): FfiUnifiedAudioTransition =
        engine.audioSetSleepTimer(mode)

    override fun audioOnSleepTimerTick(elapsedMs: Long): FfiUnifiedAudioTransition =
        engine.audioOnSleepTimerTick(elapsedMs.coerceAtLeast(0L).toULong())

    override fun audioSleepTimerPresets(): FfiSleepTimerPresets = engine.audioSleepTimerPresets()

    override fun audioSelectedSleepTimerOption(): String? = engine.audioSelectedSleepTimerOption()

    override fun audioPlaybackSpeedPresets(): FfiPlaybackSpeedPresets =
        engine.audioPlaybackSpeedPresets()

    override fun audioSetCarMode(enabled: Boolean): FfiUnifiedAudioTransition =
        engine.audioSetCarMode(enabled)

    override fun audioSetCarAyahLabel(label: String?): FfiUnifiedAudioTransition =
        engine.audioSetCarAyahLabel(label)

    override fun audioSkipMushafVerseIfHeld(forward: Boolean): FfiUnifiedAudioTransition? =
        engine.audioSkipMushafVerseIfHeld(forward)

    override fun audioResolveTrackRewayah(
        rewayahName: String?,
        rawRewayahId: String?,
        hadExplicitRewayah: Boolean,
    ): FfiResolvedTrackRewayah = engine.audioResolveTrackRewayah(
        rewayahName = rewayahName,
        rawRewayahId = rawRewayahId,
        hadExplicitRewayah = hadExplicitRewayah,
    )

    override fun audioReportSavedRewayahFallback(
        fromRewayah: RewayahId,
    ): FfiUnifiedAudioTransition = engine.audioReportSavedRewayahFallback(fromRewayah.toFfi())

    // ── Repeat Studio Controller ──────────────────────────────────────────────

    override fun audioRepeatStudioStart(req: FfiRepeatStudioRequest): FfiUnifiedAudioTransition =
        engine.audioRepeatStudioStart(req)

    override fun audioRepeatStudioStop(): FfiUnifiedAudioTransition =
        engine.audioRepeatStudioStop()

    override fun audioRepeatStudioTick(
        source: AudioSourceKind,
        positionMs: Long,
        nowMs: Long?,
        enforceSeekSettle: Boolean,
    ): FfiUnifiedAudioTransition = engine.audioRepeatStudioTick(
        source = source.toFfi(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
        nowMs = nowMs?.coerceAtLeast(0L)?.toULong(),
        enforceSeekSettle = enforceSeekSettle,
    )

    override fun audioRepeatStudioAttachTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiUnifiedAudioTransition = engine.audioRepeatStudioAttachTimings(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        rawTimings = rawTimings,
    )

    override fun audioRepeatStudioSetTimings(
        surah: Int,
        rewayatId: String?,
        reciterRewayahName: String?,
        rawTimings: List<FfiRawAyahTiming>,
    ): FfiRepeatStudioSnapshot = engine.audioRepeatStudioSetTimings(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        rawTimings = rawTimings,
    )

    override fun audioRepeatStudioSnapshot(): FfiRepeatStudioSnapshot =
        engine.audioRepeatStudioSnapshot()

    // ── Mushaf Ayah-by-Ayah Player ────────────────────────────────────────────

    override fun mushafPlayerStart(req: FfiMushafPlaybackRequest): FfiUnifiedAudioTransition =
        engine.mushafPlayerStart(req)

    override fun mushafPlayerPause(): FfiUnifiedAudioTransition = engine.mushafPlayerPause()

    override fun mushafPlayerResume(): FfiUnifiedAudioTransition = engine.mushafPlayerResume()

    override fun mushafPlayerStop(): FfiUnifiedAudioTransition = engine.mushafPlayerStop()

    override fun mushafPlayerNextVerse(): FfiUnifiedAudioTransition = engine.mushafPlayerNextVerse()

    override fun mushafPlayerPreviousVerse(): FfiUnifiedAudioTransition =
        engine.mushafPlayerPreviousVerse()

    override fun mushafPlayerTick(positionMs: Long): FfiUnifiedAudioTransition =
        engine.mushafPlayerTick(positionMs.coerceAtLeast(0L).toULong())

    override fun mushafPlayerOnSurahEnded(): FfiUnifiedAudioTransition =
        engine.mushafPlayerOnSurahEnded()

    override fun mushafPlayerOnLoadFailed(errorMessage: String): FfiUnifiedAudioTransition =
        engine.mushafPlayerOnLoadFailed(errorMessage)

    override fun mushafPlayerSetRate(rate: Float): FfiUnifiedAudioTransition =
        engine.mushafPlayerSetRate(rate.coerceIn(0.5f, 2.0f))

    override fun mushafPlayerSetDisplayedRewayah(rewayah: RewayahId): FfiUnifiedAudioTransition =
        engine.mushafPlayerSetDisplayedRewayah(rewayah.toFfi())

    override fun mushafPlayerSetRepeatCounts(
        verseRepeat: Int,
        rangeRepeat: Int,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerSetRepeatCounts(
        verseRepeat = verseRepeat.coerceAtLeast(0).toUInt(),
        rangeRepeat = rangeRepeat.coerceAtLeast(0).toUInt(),
    )

    override fun mushafPlayerSetRange(
        rangeStartSurah: Int?,
        rangeStartAyah: Int?,
        rangeEndSurah: Int?,
        rangeEndAyah: Int?,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerSetRange(
        rangeStartSurah = rangeStartSurah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
        rangeStartAyah = rangeStartAyah?.coerceAtLeast(1)?.toUShort(),
        rangeEndSurah = rangeEndSurah?.coerceIn(1, TOTAL_SURAHS)?.toUShort(),
        rangeEndAyah = rangeEndAyah?.coerceAtLeast(1)?.toUShort(),
    )

    override fun mushafPlayerProvideTimestampsJson(
        rewayatId: String,
        surah: Int,
        json: String,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerProvideTimestampsJson(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        json = json,
    )

    override fun mushafPlayerProvideCachedTimestamps(rewayatId: String, surah: Int): FfiUnifiedAudioTransition? =
        engine.mushafPlayerProvideCachedTimestamps(rewayatId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())

    override fun mushafPlayerCompleteTimingVote(
        rewayatId: String,
        timedOut: Boolean,
    ): FfiUnifiedAudioTransition = engine.mushafPlayerCompleteTimingVote(
        rewayatId = rewayatId,
        timedOut = timedOut,
    )

    // ── TimingNumberingService & Offline Cross-Surah `timestamps_v5.db` ───────

    override fun configureTimestampsCacheDb(dbPath: String) {
        engine.configureTimestampsCacheDb(dbPath)
    }

    override fun buildTimestampsCdnUrl(rewayahId: String, surah: Int): String =
        engine.buildTimestampsCdnUrl(
            rewayahId = rewayahId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun parseCdnTimestampsJson(surah: Int, json: String): List<FfiAyahTiming> =
        engine.parseCdnTimestampsJson(surah.coerceIn(1, TOTAL_SURAHS).toUShort(), json)

    override fun timestampsCacheSurahJson(
        rewayatId: String,
        surah: Int,
        json: String,
        source: String,
    ): Int = engine.timestampsCacheSurahJson(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        json = json,
        source = source,
    ).toInt()

    override fun timestampsForSurah(reciterId: String, surah: Int): List<FfiAyahTiming> =
        optionalDbCall {
            engine.timestampsForSurah(reciterId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun timestampsRawForSurah(rewayatId: String, surah: Int): List<FfiRawAyahTiming> =
        optionalDbCall {
            engine.timestampsRawForSurah(rewayatId, surah.coerceIn(1, TOTAL_SURAHS).toUShort())
        }.orEmpty()

    override fun timestampsIsSurahCachedLocally(rewayatId: String, surah: Int): Boolean =
        engine.timestampsIsSurahCachedLocally(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun timestampsIsSurahFreshLocally(rewayatId: String, surah: Int): Boolean =
        engine.timestampsIsSurahFreshLocally(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        )

    override fun timestampsLocalSurahStatus(
        rewayatId: String,
        surah: Int,
    ): FfiLocalTimestampsStatus = engine.timestampsLocalSurahStatus(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
    )

    override fun positionForVerse(reciterId: String, verseKey: VerseKey): FfiAyahTiming? =
        optionalDbCall { engine.positionForVerse(reciterId, verseKey.toFfi()) }

    override fun timingResolveSurahNumbering(
        rewayatId: String,
        surah: Int,
        timingsJson: String,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping = engine.timingResolveSurahNumbering(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timingsJson = timingsJson,
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = mushafRewayah.toFfi(),
    )

    override fun timingResolveLocalSurahNumbering(
        rewayatId: String,
        surah: Int,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiSurahTimingMapping? = optionalDbCall {
        engine.timingResolveLocalSurahNumbering(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah.toFfi(),
        )
    }

    override fun timingTrackPositionCached(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiTrackedPositionResult = engine.timingTrackPositionCached(
        rewayatId = rewayatId,
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
        reciterRewayahName = reciterRewayahName,
        mushafRewayah = mushafRewayah.toFfi(),
    )

    override fun timingLookupAyahAtPosition(
        rewayatId: String,
        surah: Int,
        positionMs: Long,
        reciterRewayahName: String?,
        mushafRewayah: RewayahId,
    ): FfiMappedAyahTiming? = optionalDbCall {
        engine.timingLookupAyahAtPosition(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            positionMs = positionMs.coerceAtLeast(0L).toULong(),
            reciterRewayahName = reciterRewayahName,
            mushafRewayah = mushafRewayah.toFfi(),
        )
    }

    override fun timingLookupWordAtPosition(
        segments: List<FfiWordTimingSegment>,
        positionMs: Long,
    ): FfiWordTimingSegment? = engine.timingLookupWordAtPosition(
        segments = segments,
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun timingIsInBasmalaIntro(
        surah: Int,
        timings: List<FfiRawAyahTiming>,
        positionMs: Long,
    ): Boolean = engine.timingIsInBasmalaIntro(
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timings = timings,
        positionMs = positionMs.coerceAtLeast(0L).toULong(),
    )

    override fun timingStartEntryForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiRawAyahTiming? = optionalDbCall {
        engine.timingStartEntryForHafsAyah(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            hafsAyah = hafsAyah.coerceAtLeast(1).toUShort(),
            reciterRewayahName = reciterRewayahName,
        )
    }

    override fun timingEntryRangeForHafsAyah(
        rewayatId: String,
        surah: Int,
        hafsAyah: Int,
        reciterRewayahName: String?,
    ): FfiEntryAyahRange? = optionalDbCall {
        engine.timingEntryRangeForHafsAyah(
            rewayatId = rewayatId,
            surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
            hafsAyah = hafsAyah.coerceAtLeast(1).toUShort(),
            reciterRewayahName = reciterRewayahName,
        )
    }

    override fun timingDiscriminatingSampleSurahs(rewayah: RewayahId): List<Int> =
        engine.timingDiscriminatingSampleSurahs(rewayah.toFfi()).map { it.toInt() }

    override fun timingDiscriminatingSampleSurahsForRewayat(
        rewayatId: String,
        rewayah: RewayahId,
    ): List<Int> = engine.timingDiscriminatingSampleSurahsForRewayat(
        rewayatId = rewayatId,
        rewayah = rewayah.toFfi(),
    ).map { it.toInt() }

    override fun timingMissingSampleSurahs(
        rewayatId: String,
        reciterRewayahName: String?,
    ): List<Int> = engine.timingMissingSampleSurahs(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
    ).map { it.toInt() }

    override fun timingKnownSetClass(
        rewayatId: String,
        reciterRewayahName: String?,
    ): FfiTimingSetClass? = engine.timingKnownSetClass(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
    )

    override fun timingCompleteSetVote(
        rewayatId: String,
        reciterRewayahName: String?,
        timedOut: Boolean,
    ): FfiTimingSetClass = engine.timingCompleteSetVote(
        rewayatId = rewayatId,
        reciterRewayahName = reciterRewayahName,
        timedOut = timedOut,
    )

    override fun timingRememberRewayah(rewayatId: String, rewayahName: String): String? =
        runCatching { engine.timingRememberRewayah(rewayatId, rewayahName) }.getOrNull()

    override fun timingGetRememberedRewayah(rewayatId: String): String? =
        engine.timingGetRememberedRewayah(rewayatId)

    override fun timingMapHafsToRewayah(
        rewayah: RewayahId,
        surah: Int,
        timings: List<FfiAyahTiming>,
    ): FfiSurahTimingMapping = engine.timingMapHafsToRewayah(
        rewayah = rewayah.toFfi(),
        surah = surah.coerceIn(1, TOTAL_SURAHS).toUShort(),
        timings = timings,
    )

    override fun resolveAdhkarAudio(superId: String?, dhikrId: String): FfiAdhkarAudioRef? =
        optionalDbCall { engine.resolveAdhkarAudio(superId, dhikrId) }

    override fun recordListeningHistory(
        entry: FfiListeningHistoryEntry,
        incrementPlays: Boolean,
    ) {
        runCatching { engine.recordListeningHistory(entry, incrementPlays) }
            .onFailure { err -> Log.w(TAG, "recordListeningHistory failed for ${entry.id}", err) }
    }

    override fun updateListeningPosition(
        reciterId: String,
        rewayatId: String?,
        surahNumber: Int,
        positionMs: Long,
        durationMs: Long,
        updatedAtMs: Long,
    ) {
        runCatching {
            engine.updateListeningPosition(
                reciterId = reciterId,
                rewayatId = rewayatId,
                surahNumber = surahNumber.coerceIn(1, TOTAL_SURAHS).toUShort(),
                positionMs = positionMs.coerceAtLeast(0L).toULong(),
                durationMs = durationMs.coerceAtLeast(0L).toULong(),
                updatedAtMs = updatedAtMs,
            )
        }.onFailure { err -> Log.w(TAG, "updateListeningPosition failed for $reciterId:$surahNumber", err) }
    }

    override fun updateUploadListeningPosition(uploadId: String, positionMs: Long, durationMs: Long) {
        runCatching {
            val entry = engine.listListeningHistory(UPLOAD_HISTORY_LOOKUP_LIMIT)
                .firstOrNull { it.isUserUpload && it.userRecitationId == uploadId }
                ?: return
            engine.recordListeningHistory(
                entry.copy(
                    positionMs = positionMs.coerceAtLeast(0L).toULong(),
                    durationMs = durationMs.coerceAtLeast(0L).toULong(),
                ),
                incrementPlays = false,
            )
        }.onFailure { err -> Log.w(TAG, "updateUploadListeningPosition failed for $uploadId", err) }
    }

    override fun listFavoriteSurahs(): List<FfiFavoriteSurah> =
        runCatching { engine.listFavoriteSurahs() }.getOrDefault(emptyList())

    override fun toggleFavoriteSurah(
        surahNumber: Int,
        reciterId: String?,
        rewayatId: String?,
        userRecitationId: String?,
        nowMs: Long,
    ): Boolean = engine.toggleFavoriteSurah(
        surahNumber = surahNumber.coerceIn(1, TOTAL_SURAHS).toUShort(),
        reciterId = reciterId,
        rewayatId = rewayatId,
        userRecitationId = userRecitationId,
        nowMs = nowMs,
    )

    // ── Localization (bayaan-i18n) ────────────────────────────────────────────

    override fun getSupportedLanguages(): List<LanguageCode> =
        engine.supportedLanguages().map { it.toAppModel() }

    override fun languageConfigs(): List<FfiLanguageConfig> = engine.languageConfigs()

    override fun currentLanguage(): LanguageCode = engine.currentLanguage().toAppModel()

    override fun setLanguage(language: LanguageCode) {
        engine.setLanguage(language.toFfi())
    }

    override fun formatNumber(value: Long): String = engine.formatNumber(value)

    override fun translate(key: String): String = engine.translate(key)

    override fun translateWith(key: String, params: Map<String, String>): String =
        engine.translateWith(
            key = key,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        )

    override fun translatePlural(key: String, count: Long, params: Map<String, String>): String =
        engine.translatePlural(
            key = key,
            count = count,
            params = params.entries.map { FfiTranslationParam(key = it.key, value = it.value) },
        )

    override fun localizedString(namespace: String, key: String, fallback: String): String {
        val lookupKey = "$namespace:$key"
        val translated = engine.translate(lookupKey)
        return if (translated == lookupKey) fallback else translated
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) {
            clearObserver()
            engine.close()
        }
    }

    private inline fun <T> optionalDbCall(block: () -> T): T? = try {
        block()
    } catch (_: BayaanException.DatabaseNotOpen) {
        null
    } catch (_: BayaanException.NotFound) {
        // The layout database is not unpacked yet, or unpacking it failed.
        null
    }

    private class WeakEngineObserver(
        private val ownerRef: WeakReference<UniFfiBayaanNativeEngine>,
    ) : BayaanEngineObserver {
        override fun onEngineEvent(event: FfiEngineEvent) {
            ownerRef.get()?.dispatchEngineEvent(event)
        }
    }

    companion object {
        private const val TAG = "UniFfiBayaanEngine"
        private const val UPLOAD_HISTORY_LOOKUP_LIMIT = 200u
        const val BAYAAN_DATA_DIR: String = "bayaan_data"
        const val USER_DB_FILENAME: String = "bayaan_user.db"

        /**
         * **Phase 1 Non-Blocking Cold Launch (`FFI_SPEC.md` §1.1):**
         * Ensures `filesDir/bayaan_data/` exists, opens ONLY `UserDb` (WAL mode) + embedded
         * `en`/`ar` `LocaleStore` via `BayaanEngine.openFast` in `< 15 ms`, and attaches the
         * typed [BayaanEngineObserver].
         *
         * Follow immediately with off-main [hydrateBackground] (or [reloadAssetsDir] after
         * first-launch APK asset extraction).
         */
        fun openFast(
            context: Context,
            initialLanguage: LanguageCode = LanguageCode.EN,
        ): UniFfiBayaanNativeEngine {
            val appCtx = context.applicationContext ?: context
            val dataRoot = File(appCtx.filesDir, BAYAAN_DATA_DIR).apply { mkdirs() }
            val userDbPath = File(appCtx.filesDir, USER_DB_FILENAME).absolutePath
            val rustEngine = BayaanEngine.openFast(
                assetsDir = dataRoot.absolutePath,
                userDbPath = userDbPath,
                initialLanguage = initialLanguage.toFfi(),
                memoryTier = detectMemoryTier(appCtx),
            )
            // Wire RN v2 SQLite directory if present so local timestamps_v5.db reads offline immediately.
            val rnSqliteDir = File(appCtx.filesDir, "SQLite")
            if (rnSqliteDir.isDirectory) {
                runCatching { rustEngine.configureRnSqliteDir(rnSqliteDir.absolutePath) }
            }
            Log.i(TAG, "Opened Rust BayaanEngine via openFast (assets=${dataRoot.absolutePath}, userDb=$userDbPath)")
            return UniFfiBayaanNativeEngine(
                initialEngine = rustEngine,
                assetsRootDir = dataRoot,
            )
        }

        /**
         * Creates an in-memory Rust [BayaanEngine] requiring zero external files on disk
         * (for host-JNI unit tests, Robolectric, and Compose previews).
         */
        fun inMemory(): UniFfiBayaanNativeEngine =
            UniFfiBayaanNativeEngine(
                initialEngine = BayaanEngine.inMemory(),
                assetsRootDir = null,
            )

        private fun detectMemoryTier(context: Context): FfiMemoryTier {
            val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
                ?: return FfiMemoryTier.STANDARD4_GB
            val info = ActivityManager.MemoryInfo()
            activityManager.getMemoryInfo(info)
            val totalRamMb = info.totalMem / (1024L * 1024L)
            return when {
                totalRamMb <= 2560L -> FfiMemoryTier.LOW_RAM2_GB
                totalRamMb <= 5120L -> FfiMemoryTier.STANDARD4_GB
                else -> FfiMemoryTier.TABLET
            }
        }
    }
}
