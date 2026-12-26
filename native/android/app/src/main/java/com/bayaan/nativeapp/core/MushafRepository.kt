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

/** Mushaf layout, shaping, overlays and hit tests off the main thread. */
interface MushafRepository {

    // ── Mushaf Layout, Rust Shaping, QCF V4, Overlays & Hit-Testing ───────────

    suspend fun getMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
    ): PageLayout

    /**
     * Shapes a 604-page Mushaf layout via Rust `rustybuzz` for one of the 4 canonical
     * `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), honoring
     * Hafs-only IndoPak/Tajweed gating and cooperative [FfiCancellationToken] cancellation.
     */
    suspend fun shapeMushafPageForRenderer(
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

    suspend fun resolveMushafRenderer(
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ): FfiRendererResolution

    /** Strictly validates `pageNumber` against Rust `validateMushafPage` (1..604 across all scripts). */
    fun validateMushafPage(script: MushafScript, pageNumber: Int): Boolean

    suspend fun qcfGetPage(pageNumber: Int): FfiQcfPage?

    suspend fun layoutQcfPageByNumber(
        pageNumber: Int,
        fontTtfBytes: ByteArray?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>

    suspend fun layoutQcfPageFromFontFile(
        pageNumber: Int,
        fontPath: String?,
        contentWidth: Float,
        contentHeight: Float,
        contentMarginLeft: Float,
        paddingTop: Float,
        baseLineHeight: Float,
        centerOpeningPages: Boolean,
    ): List<FfiQcfPlacedLine>

    /** Pure-Rust OpenType `COLR`/`CPAL` binary patcher (`"v4"`, `"v4-dark"`, `"v4-mono"`). */
    suspend fun patchQcfFontVariant(ttfBytes: ByteArray, variant: String): ByteArray

    suspend fun hitTestQcfPage(pageNumber: Int, x: Float, y: Float): FfiQcfWordHit?

    /** Records a QCF typeface load into Rust's 24-typeface LRU across `v4`/`v4-dark`/`v4-mono`. */
    fun qcfRecordTypefaceLoaded(
        pageNumber: Int,
        variant: String,
        byteSize: Long,
    ): FfiQcfTypefaceInsertResult

    fun qcfFontPathForPage(documentsDir: String, pageNumber: Int): String

    suspend fun qcfSweepLegacyFonts(documentsDir: String): FfiQcfLegacyCleanupReport

    suspend fun planQcfPageDownload(documentsDir: String, pageNumber: Int): DownloadPlan

    suspend fun qcfCommitStagedFont(documentsDir: String, pageNumber: Int): String?

    /**
     * Resolves a normalized page coordinate `(normalizedX, normalizedY)` in `0f..1f`
     * to the tapped verse/word in Rust's Mushaf page layout engine.
     */
    suspend fun hitTestMushafPage(
        pageNumber: Int,
        script: MushafScript,
        rewayah: RewayahId,
        normalizedX: Float,
        normalizedY: Float,
    ): MushafHitResult?

    suspend fun hitTestDetailed(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        viewportWidth: Float,
        viewportHeight: Float,
        x: Float,
        y: Float,
    ): FfiMushafTapHit?

    suspend fun selectVerseUnitsInRange(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        startWordId: Long,
        currentWordId: Long? = null,
    ): FfiVerseUnitSelection?

    suspend fun rewayahVerseUnitsForSurah(rewayah: RewayahId, surah: Int): List<FfiVerseUnit>

    suspend fun getPageRewayahDiffs(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): FfiPageRewayahDiffs?

    suspend fun getPageAllahNameSpansColored(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        colorKey: String,
        darkMode: Boolean,
    ): List<FfiLineAllahNameSpans>

    suspend fun getPageAllahNameWordKeys(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): Set<String>

    suspend fun getPageThemeZebraEntries(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
    ): List<FfiPageThemeZebraEntry>

    suspend fun getPageDecorations(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        numbering: NumberingSystem = NumberingSystem.ARAB,
    ): FfiPageDecorations?

    suspend fun getPageSpread(script: MushafScript, pageNumber: Int): FfiPageSpread

    suspend fun getPageBounds(script: MushafScript, pageNumber: Int): FfiPageBounds?

    suspend fun getRewayahBasmalaText(rewayah: RewayahId, surah: Int? = null): String

    suspend fun getRewayahMeta(rewayah: RewayahId): FfiRewayahMeta

    suspend fun getAllRewayahMeta(): List<FfiRewayahMeta>

    fun getVerseHighlightPalette(): List<FfiVerseHighlightColorSpec>

    fun getAllahNameHighlightOptions(): List<FfiAllahNameHighlightOption>

    fun getTajweedRuleDefinitions(): List<FfiTajweedRuleMeta>

    suspend fun getVerseByVersePage(
        script: MushafScript,
        rewayah: RewayahId,
        pageNumber: Int,
        darkMode: Boolean,
        tajweedEnabled: Boolean,
        numbering: NumberingSystem = NumberingSystem.ARAB,
    ): FfiReadingPageProjection?

    suspend fun getVerseArabicText(rewayah: RewayahId, verseKey: VerseKey): String

    suspend fun getVerseTransliteration(verseKey: VerseKey): String

    /** The transliteration with its underline and bold tags. */
    suspend fun getVerseTransliterationMarkup(verseKey: VerseKey): String =
        getVerseTransliteration(verseKey)

    suspend fun prefetchMushafNeighbors(
        script: MushafScript,
        rewayah: RewayahId,
        currentPage: Int,
    ): Int

    /** Evicts Rust's bounded Mushaf LRU cache under Android `ComponentCallbacks2.onTrimMemory`. */
    fun onMemoryPressure(trimLevel: Int = 0)
}
