package com.bayaan.nativeapp.share

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiStudioShareCardRequest
import com.bayaan.core.ffi.listShareReadingThemes as ffiListShareReadingThemes
import com.bayaan.core.ffi.planShareCard as ffiPlanShareCard
import com.bayaan.core.ffi.planStudioShareCard as ffiPlanStudioShareCard
import com.bayaan.core.ffi.shareAdhkarUrl as ffiShareAdhkarUrl
import com.bayaan.core.ffi.shareAnchorUrl as ffiShareAnchorUrl
import com.bayaan.core.ffi.shareCanvasSize as ffiShareCanvasSize
import com.bayaan.core.ffi.shareDhikrUrl as ffiShareDhikrUrl
import com.bayaan.core.ffi.shareFormatAsTextMessage as ffiShareFormatAsTextMessage
import com.bayaan.core.ffi.shareFormatCitation as ffiShareFormatCitation
import com.bayaan.core.ffi.shareFormatQuranTextCitation as ffiShareFormatQuranTextCitation
import com.bayaan.core.ffi.shareMushafUrl as ffiShareMushafUrl
import com.bayaan.core.ffi.shareRecitationUrl as ffiShareRecitationUrl
import com.bayaan.core.ffi.shareReciterUrl as ffiShareReciterUrl
import com.bayaan.core.ffi.shareResolveTheme as ffiShareResolveTheme
import com.bayaan.core.ffi.shareStarburstPathData as ffiShareStarburstPathData
import com.bayaan.core.ffi.shareSurahUrl as ffiShareSurahUrl
import com.bayaan.core.ffi.shareVerseUrl as ffiShareVerseUrl
import com.bayaan.core.ffi.studioAddVerseMarker as ffiStudioAddVerseMarker
import com.bayaan.core.ffi.studioQcfSurahNameChar as ffiStudioQcfSurahNameChar
import com.bayaan.core.ffi.studioShareCardColors as ffiStudioShareCardColors
import com.bayaan.core.ffi.wrapShareWords as ffiWrapShareWords
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId

/**
 * Pure-Rust Share Card planning & formatting gateway.
 * Production and live-JNI tests strictly use [RustShareCardBridge] (zero Kotlin layout math).
 */
interface ShareCardPlanning {
    fun planCard(request: ShareCardRequest): ShareCardPlan

    fun planStudioCard(
        request: FfiStudioShareCardRequest,
        engine: BayaanEngine? = null,
        rewayah: RewayahId = RewayahId.HAFS,
    ): StudioShareCardPlan

    fun listReadingThemes(): List<ShareReadingTheme>

    fun resolveTheme(theme: ShareCardTheme): ResolvedShareTheme

    fun studioColors(isDarkMode: Boolean): StudioCardColors

    fun canvasSize(aspect: ShareAspect): Pair<Int, Int>

    fun starburstPathData(): String

    fun formatCitation(surahName: String, surahNumber: Int, ayahStart: Int, ayahEnd: Int): String

    fun formatAsTextMessage(
        verseTexts: List<String>,
        translation: String?,
        verseRef: String,
        rewayahSlug: String? = null,
        rewayahShortLabel: String? = null,
    ): String

    fun formatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String? = null,
        rewayahShortLabel: String? = null,
    ): String

    fun verseUrl(surah: Int, ayah: Int, isLightTheme: Boolean, rewayahSlug: String? = null): String

    fun anchorUrl(anchorKey: String, isLightTheme: Boolean, rewayahSlug: String? = null): String?

    fun surahUrl(surah: Int, ayah: Int? = null): String

    fun mushafUrl(page: Int, isLightTheme: Boolean): String

    fun reciterUrl(slug: String): String

    fun recitationUrl(
        reciterSlug: String,
        surahNum: Int,
        rewayahId: String? = null,
        timestampSec: Long? = null,
    ): String

    fun adhkarUrl(superId: String): String

    fun dhikrUrl(superId: String, dhikrId: String): String

    fun addVerseMarker(text: String): String

    fun qcfSurahNameChar(surahNumber: Int): String?

    fun wrapWords(advanceWidths: List<Float>, spaceWidth: Float, maxWidth: Float): List<ShareLineBreak>

    fun studioFontFilename(
        engine: BayaanEngine?,
        rewayah: RewayahId,
        script: MushafScript? = null,
    ): String
}

/** Production [ShareCardPlanning] delegating 100% of calls directly to Rust UniFFI bindings. */
object RustShareCardBridge : ShareCardPlanning {

    override fun planCard(request: ShareCardRequest): ShareCardPlan =
        ShareCardPlan.fromFfi(ffiPlanShareCard(request.toFfi()))

    override fun planStudioCard(
        request: FfiStudioShareCardRequest,
        engine: BayaanEngine?,
        rewayah: RewayahId,
    ): StudioShareCardPlan {
        val raw = if (engine != null) {
            engine.planStudioShareCardForRewayah(rewayah.toFfiRewayah(), request)
        } else {
            ffiPlanStudioShareCard(request)
        }
        return StudioShareCardPlan.fromFfi(raw)
    }

    override fun listReadingThemes(): List<ShareReadingTheme> =
        ffiListShareReadingThemes().map(ShareReadingTheme::fromFfi)

    override fun resolveTheme(theme: ShareCardTheme): ResolvedShareTheme =
        ResolvedShareTheme.fromFfi(ffiShareResolveTheme(theme.toFfi()))

    override fun studioColors(isDarkMode: Boolean): StudioCardColors =
        StudioCardColors.fromFfi(ffiStudioShareCardColors(isDarkMode))

    override fun canvasSize(aspect: ShareAspect): Pair<Int, Int> {
        val size = ffiShareCanvasSize(aspect.toFfi())
        return size.width.toInt() to size.height.toInt()
    }

    override fun starburstPathData(): String = ffiShareStarburstPathData()

    override fun formatCitation(
        surahName: String,
        surahNumber: Int,
        ayahStart: Int,
        ayahEnd: Int,
    ): String = ffiShareFormatCitation(
        surahName = surahName,
        surahNumber = surahNumber.coerceAtLeast(0).toUInt(),
        ayahStart = ayahStart.coerceAtLeast(0).toUInt(),
        ayahEnd = ayahEnd.coerceAtLeast(0).toUInt(),
    )

    override fun formatAsTextMessage(
        verseTexts: List<String>,
        translation: String?,
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?,
    ): String = ffiShareFormatAsTextMessage(
        verseTexts = verseTexts,
        translation = translation,
        verseRef = verseRef,
        rewayahSlug = rewayahSlug,
        rewayahShortLabel = rewayahShortLabel,
    )

    override fun formatQuranTextCitation(
        verseRef: String,
        rewayahSlug: String?,
        rewayahShortLabel: String?,
    ): String = ffiShareFormatQuranTextCitation(
        verseRef = verseRef,
        rewayahSlug = rewayahSlug,
        rewayahShortLabel = rewayahShortLabel,
    )

    override fun verseUrl(
        surah: Int,
        ayah: Int,
        isLightTheme: Boolean,
        rewayahSlug: String?,
    ): String = ffiShareVerseUrl(
        surah = surah.coerceIn(1, 114).toUShort(),
        ayah = ayah.coerceAtLeast(1).toUShort(),
        isLightTheme = isLightTheme,
        rewayah = rewayahSlug,
    )

    override fun anchorUrl(
        anchorKey: String,
        isLightTheme: Boolean,
        rewayahSlug: String?,
    ): String? = ffiShareAnchorUrl(
        anchorKey = anchorKey,
        isLightTheme = isLightTheme,
        rewayah = rewayahSlug,
    )

    override fun surahUrl(surah: Int, ayah: Int?): String = ffiShareSurahUrl(
        surah = surah.coerceIn(1, 114).toUShort(),
        ayah = ayah?.coerceAtLeast(1)?.toUShort(),
    )

    override fun mushafUrl(page: Int, isLightTheme: Boolean): String = ffiShareMushafUrl(
        page = page.coerceIn(1, 604).toUShort(),
        isLightTheme = isLightTheme,
    )

    override fun reciterUrl(slug: String): String = ffiShareReciterUrl(slug)

    override fun recitationUrl(
        reciterSlug: String,
        surahNum: Int,
        rewayahId: String?,
        timestampSec: Long?,
    ): String = ffiShareRecitationUrl(
        reciterSlug = reciterSlug,
        surahNum = surahNum.coerceIn(1, 114).toUShort(),
        rewayahId = rewayahId,
        timestampSec = timestampSec?.takeIf { it > 0L }?.toULong(),
    )

    override fun adhkarUrl(superId: String): String = ffiShareAdhkarUrl(superId)

    override fun dhikrUrl(superId: String, dhikrId: String): String =
        ffiShareDhikrUrl(superId, dhikrId)

    override fun addVerseMarker(text: String): String = ffiStudioAddVerseMarker(text)

    override fun qcfSurahNameChar(surahNumber: Int): String? =
        ffiStudioQcfSurahNameChar(surahNumber.coerceIn(1, 114).toUShort())

    override fun wrapWords(
        advanceWidths: List<Float>,
        spaceWidth: Float,
        maxWidth: Float,
    ): List<ShareLineBreak> = ffiWrapShareWords(advanceWidths, spaceWidth, maxWidth)
        .map(ShareLineBreak::fromFfi)

    override fun studioFontFilename(
        engine: BayaanEngine?,
        rewayah: RewayahId,
        script: MushafScript?,
    ): String = engine?.studioFontFilenameForRewayah(
        rewayah = rewayah.toFfiRewayah(),
        script = script?.toFfiScript(),
    ) ?: when (script) {
        MushafScript.INDO_PAK -> "DigitalKhattIndoPak.otf"
        MushafScript.MADANI_1405 -> "DigitalKhattQuranicV1.otf"
        else -> "DigitalKhattFont.otf"
    }
}

internal fun RewayahId.toFfiRewayah(): FfiRewayahId = when (this) {
    RewayahId.HAFS -> FfiRewayahId.HAFS
    RewayahId.WARSH -> FfiRewayahId.WARSH
    RewayahId.QALUN -> FfiRewayahId.QALUN
    RewayahId.DURI -> FfiRewayahId.DURI
    RewayahId.SUSI -> FfiRewayahId.SUSI
    RewayahId.SHUBAH -> FfiRewayahId.SHUBAH
    RewayahId.QUNBUL -> FfiRewayahId.QUNBUL
    RewayahId.BAZZI -> FfiRewayahId.BAZZI
}

internal fun MushafScript.toFfiScript(): FfiMushafScript = when (this) {
    MushafScript.MADANI_1405 -> FfiMushafScript.MADANI1405
    MushafScript.MADANI_1421 -> FfiMushafScript.MADANI1421
    MushafScript.MADANI_1441 -> FfiMushafScript.MADANI1441
    MushafScript.INDO_PAK -> FfiMushafScript.INDO_PAK
    MushafScript.QCF_V1 -> FfiMushafScript.QCF_V1
    MushafScript.QCF_V2 -> FfiMushafScript.QCF_V2
}

internal fun FfiMushafScript.toAppScript(): MushafScript = when (this) {
    FfiMushafScript.MADANI1405 -> MushafScript.MADANI_1405
    FfiMushafScript.MADANI1421 -> MushafScript.MADANI_1421
    FfiMushafScript.MADANI1441 -> MushafScript.MADANI_1441
    FfiMushafScript.INDO_PAK -> MushafScript.INDO_PAK
    FfiMushafScript.QCF_V1 -> MushafScript.QCF_V1
    FfiMushafScript.QCF_V2 -> MushafScript.QCF_V2
}
