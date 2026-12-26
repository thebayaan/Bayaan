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
import com.bayaan.core.models.DownloadPlan
import com.bayaan.nativeapp.core.model.MushafHitResult
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PageLayout
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey

/** Mushaf pages, their shaping, overlays and hit tests, read from the Rust engine. */
interface NativeMushafStore {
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
}
