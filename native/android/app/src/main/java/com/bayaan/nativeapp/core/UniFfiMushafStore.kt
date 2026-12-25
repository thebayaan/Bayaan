package com.bayaan.nativeapp.core

import android.util.Log
import com.bayaan.core.ffi.BayaanEngine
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
import com.bayaan.core.ffi.patchQcfFontVariant as ffiPatchQcfFontVariant
import com.bayaan.core.models.DownloadPlan
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.TOTAL_SURAHS
import com.bayaan.nativeapp.core.model.VerseKey

/** [NativeMushafStore] over the Rust engine. */
internal class UniFfiMushafStore(
    private val engine: BayaanEngine,
) : NativeMushafStore {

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

    private companion object {
        const val TAG = "UniFfiBayaanEngine"
    }
}
