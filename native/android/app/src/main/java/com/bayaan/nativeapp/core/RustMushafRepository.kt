package com.bayaan.nativeapp.core

import com.bayaan.core.ffi.FfiAllahNameHighlightOption
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiLineAllahNameSpans
import com.bayaan.core.ffi.FfiMushafTapHit
import com.bayaan.core.ffi.FfiPageBounds
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.core.ffi.FfiPageRewayahDiffs
import com.bayaan.core.ffi.FfiPageSpread
import com.bayaan.core.ffi.FfiPageThemeZebraEntry
import com.bayaan.core.ffi.FfiQcfLegacyCleanupReport
import com.bayaan.core.ffi.FfiQcfPage
import com.bayaan.core.ffi.FfiQcfPlacedLine
import com.bayaan.core.ffi.FfiQcfTypefaceInsertResult
import com.bayaan.core.ffi.FfiQcfWordHit
import com.bayaan.core.ffi.FfiReadingPageProjection
import com.bayaan.core.ffi.FfiRendererResolution
import com.bayaan.core.ffi.FfiRendererShapedPageBundle
import com.bayaan.core.ffi.FfiRewayahMeta
import com.bayaan.core.ffi.FfiTajweedRuleMeta
import com.bayaan.core.ffi.FfiVerseHighlightColorSpec
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.core.ffi.FfiVerseUnitSelection
import com.bayaan.core.models.BayaanException
import com.bayaan.core.models.DownloadPlan
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.search.withCancellableFfi
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.withContext

/** [MushafRepository] over [BayaanNativeEngine]. */
internal class RustMushafRepository(
    private val nativeEngine: BayaanNativeEngine,
    private val ioDispatcher: CoroutineDispatcher,
    private val onMushafPageUnreadable: () -> Unit,
) : MushafRepository {

    // ── Mushaf Layout, Rust Shaping, QCF V4, Overlays & Hit-Testing ───────────

    override suspend fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout = withContext(ioDispatcher) {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        val page = try {
            nativeEngine.getMushafPage(clamped, script, rewayah)
        } catch (failure: BayaanException) {
            onMushafPageUnreadable()
            throw failure
        }
        if (page == null) onMushafPageUnreadable()
        page ?: PageLayout(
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

    override suspend fun getVerseTransliterationMarkup(verseKey: VerseKey): String =
        withContext(ioDispatcher) {
            nativeEngine.getVerseTransliterationMarkup(verseKey)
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
}
