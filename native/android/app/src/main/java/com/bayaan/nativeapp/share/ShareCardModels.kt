package com.bayaan.nativeapp.share

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiRect
import com.bayaan.core.ffi.FfiShareBasmallahPlan
import com.bayaan.core.ffi.FfiShareCardAspect
import com.bayaan.core.ffi.FfiShareCardBackground
import com.bayaan.core.ffi.FfiShareCardPalette
import com.bayaan.core.ffi.FfiShareCardPlan
import com.bayaan.core.ffi.FfiShareCardRequest
import com.bayaan.core.ffi.FfiShareCardTheme
import com.bayaan.core.ffi.FfiShareHeaderPlan
import com.bayaan.core.ffi.FfiShareLineBreak
import com.bayaan.core.ffi.FfiShareReadingTheme
import com.bayaan.core.ffi.FfiShareResolvedTheme
import com.bayaan.core.ffi.FfiShareStarburstPlacement
import com.bayaan.core.ffi.FfiShareTextBlockPlan
import com.bayaan.core.ffi.FfiShareTextMeasure
import com.bayaan.core.ffi.FfiShareThemeMode
import com.bayaan.core.ffi.FfiShareWatermarkPlan
import com.bayaan.core.ffi.FfiStudioBasmallahPlan
import com.bayaan.core.ffi.FfiStudioCardColors
import com.bayaan.core.ffi.FfiStudioHostMetrics
import com.bayaan.core.ffi.FfiStudioRewayahLabelPlan
import com.bayaan.core.ffi.FfiStudioShareCardPlan
import com.bayaan.core.ffi.FfiStudioShareCardRequest
import com.bayaan.core.ffi.FfiStudioSurahSectionPlan
import com.bayaan.core.ffi.FfiStudioVerseEntry
import com.bayaan.core.ffi.FfiStudioVerseTextRun
import com.bayaan.core.ffi.FfiStudioWatermarkPlan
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
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.core.models.MushafScript as FfiMushafScript
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.core.models.VerseKey as FfiVerseKey
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId

/**
 * Thin Kotlin projections over the shared Rust `crates/bayaan-hifz/src/share/` planner,
 * studio engine, theme resolver, and URL/citation formatters.
 *
 * ZERO duplicated layout math, theme palettes, luminance checks, wrapping logic, or starburst SVG
 * paths exist in Kotlin — every calculation executes in Rust via UniFFI (`com.bayaan.core.ffi.*`).
 */

/** Output aspect ratio for fixed-frame Share Cards (`planShareCard`). */
enum class ShareAspect(val width: Int, val height: Int, val label: String) {
    SQUARE(1080, 1080, "1:1"),
    STORY(1080, 1920, "9:16"),
    LANDSCAPE(1920, 1080, "16:9");

    fun toFfi(): FfiShareCardAspect = when (this) {
        SQUARE -> FfiShareCardAspect.SQUARE1X1
        STORY -> FfiShareCardAspect.STORY9X16
        LANDSCAPE -> FfiShareCardAspect.LANDSCAPE16X9
    }
}

enum class ShareThemeMode {
    LIGHT,
    DARK;

    fun toFfi(): FfiShareThemeMode = when (this) {
        LIGHT -> FfiShareThemeMode.LIGHT
        DARK -> FfiShareThemeMode.DARK
    }

    companion object {
        fun fromFfi(mode: FfiShareThemeMode): ShareThemeMode = when (mode) {
            FfiShareThemeMode.LIGHT -> LIGHT
            FfiShareThemeMode.DARK -> DARK
        }
    }
}

data class ShareRect(val x: Float, val y: Float, val width: Float, val height: Float) {
    val right: Float get() = x + width
    val bottom: Float get() = y + height

    companion object {
        fun fromFfi(r: FfiRect): ShareRect = ShareRect(r.x, r.y, r.width, r.height)
    }
}

/** Word slice `[start, end)` on a wrapped line and its measured width. */
data class ShareLineBreak(val start: Int, val end: Int, val width: Float) {
    companion object {
        fun fromFfi(lb: FfiShareLineBreak): ShareLineBreak =
            ShareLineBreak(lb.start.toInt(), lb.end.toInt(), lb.width)
    }
}

/** Word advances measured by the host `Paint` at [ShareCardMetrics.MEASURE_REF_SIZE]. */
data class ShareTextMeasure(
    val wordWidths: List<Float>,
    val spaceWidth: Float,
) {
    fun toFfi(): FfiShareTextMeasure = FfiShareTextMeasure(
        wordWidths = wordWidths,
        spaceWidth = spaceWidth,
    )
}

/** Canonical reading theme hydrated strictly from Rust `listShareReadingThemes()`. */
data class ShareReadingTheme(
    val id: String,
    val name: String,
    val mode: ShareThemeMode,
    val background: Int,
    val backgroundSecondary: Int,
    val text: Int,
    val textSecondary: Int,
    val card: Int,
) {
    companion object {
        fun fromFfi(t: FfiShareReadingTheme): ShareReadingTheme = ShareReadingTheme(
            id = t.id,
            name = t.name,
            mode = ShareThemeMode.fromFfi(t.mode),
            background = t.background.toInt(),
            backgroundSecondary = t.backgroundSecondary.toInt(),
            text = t.text.toInt(),
            textSecondary = t.textSecondary.toInt(),
            card = t.card.toInt(),
        )
    }
}

data class SharePalette(
    val mode: ShareThemeMode,
    val text: Int,
    val secondary: Int,
    val divider: Int,
) {
    companion object {
        fun fromFfi(p: FfiShareCardPalette): SharePalette = SharePalette(
            mode = ShareThemeMode.fromFfi(p.mode),
            text = p.text.toInt(),
            secondary = p.secondary.toInt(),
            divider = p.divider.toInt(),
        )
    }
}

/** Background fill resolved by Rust `shareResolveTheme` / `planShareCard`. */
sealed interface ShareCardBackground {
    data class Solid(val color: Int) : ShareCardBackground
    data class Linear(val from: Int, val to: Int, val angleDeg: Float) : ShareCardBackground

    companion object {
        fun fromFfi(bg: FfiShareCardBackground): ShareCardBackground = when (bg) {
            is FfiShareCardBackground.Solid -> Solid(bg.color.toInt())
            is FfiShareCardBackground.Linear -> Linear(
                from = bg.from.toInt(),
                to = bg.to.toInt(),
                angleDeg = bg.angleDeg,
            )
        }
    }
}

/** User theme choice forwarded to Rust `planShareCard` / `shareResolveTheme`. */
sealed interface ShareCardTheme {
    data class Classic(val mode: ShareThemeMode) : ShareCardTheme
    data class Reading(val themeId: String) : ShareCardTheme
    data class CustomGradient(val from: Int, val to: Int, val angleDeg: Float) : ShareCardTheme

    fun toFfi(): FfiShareCardTheme = when (this) {
        is Classic -> FfiShareCardTheme.Classic(mode.toFfi())
        is Reading -> FfiShareCardTheme.Reading(themeId)
        is CustomGradient -> FfiShareCardTheme.CustomGradient(
            from = from.toUInt(),
            to = to.toUInt(),
            angleDeg = angleDeg,
        )
    }
}

/** Named 2-stop gradient preset whose palette/contrast is computed strictly in Rust. */
data class ShareGradientPreset(
    val id: String,
    val label: String,
    val theme: ShareCardTheme.CustomGradient,
    val i18nKey: String = "",
)

data class ResolvedShareTheme(
    val background: ShareCardBackground,
    val palette: SharePalette,
) {
    companion object {
        fun fromFfi(r: FfiShareResolvedTheme): ResolvedShareTheme = ResolvedShareTheme(
            background = ShareCardBackground.fromFfi(r.background),
            palette = SharePalette.fromFfi(r.palette),
        )
    }
}

data class ShareStarburstPlacement(
    val x: Float,
    val y: Float,
    val scale: Float,
    val width: Float,
    val height: Float,
) {
    companion object {
        fun fromFfi(s: FfiShareStarburstPlacement): ShareStarburstPlacement =
            ShareStarburstPlacement(s.x, s.y, s.scale, s.width, s.height)
    }
}

data class ShareCardRequest(
    val aspect: ShareAspect,
    val theme: ShareCardTheme,
    val surahNumber: Int,
    val surahName: String,
    val ayahStart: Int,
    val ayahEnd: Int,
    val verse: ShareTextMeasure,
    val translations: List<ShareTextMeasure>,
    val basmallahWidth: Float,
    val surahNameWidth: Float,
    val showWatermark: Boolean,
    val watermarkTextWidth: Float,
) {
    fun toFfi(): FfiShareCardRequest = FfiShareCardRequest(
        aspect = aspect.toFfi(),
        theme = theme.toFfi(),
        surahNumber = surahNumber.coerceAtLeast(0).toUInt(),
        surahName = surahName,
        ayahStart = ayahStart.coerceAtLeast(0).toUInt(),
        ayahEnd = ayahEnd.coerceAtLeast(0).toUInt(),
        verse = verse.toFfi(),
        translations = translations.map { it.toFfi() },
        basmallahWidth = basmallahWidth,
        surahNameWidth = surahNameWidth,
        showWatermark = showWatermark,
        watermarkTextWidth = watermarkTextWidth,
    )
}

data class ShareTextBlockPlan(
    val fontSize: Float,
    val lineHeight: Float,
    val rect: ShareRect,
    val lines: List<ShareLineBreak>,
) {
    companion object {
        fun fromFfi(b: FfiShareTextBlockPlan): ShareTextBlockPlan = ShareTextBlockPlan(
            fontSize = b.fontSize,
            lineHeight = b.lineHeight,
            rect = ShareRect.fromFfi(b.rect),
            lines = b.lines.map(ShareLineBreak::fromFfi),
        )
    }
}

data class ShareHeaderPlan(
    val citationFontSize: Float,
    val citationRect: ShareRect,
    val ruleRect: ShareRect,
) {
    companion object {
        fun fromFfi(h: FfiShareHeaderPlan): ShareHeaderPlan = ShareHeaderPlan(
            citationFontSize = h.citationFontSize,
            citationRect = ShareRect.fromFfi(h.citationRect),
            ruleRect = ShareRect.fromFfi(h.ruleRect),
        )
    }
}

data class ShareBasmallahPlan(val fontSize: Float, val rect: ShareRect) {
    companion object {
        fun fromFfi(b: FfiShareBasmallahPlan): ShareBasmallahPlan =
            ShareBasmallahPlan(b.fontSize, ShareRect.fromFfi(b.rect))
    }
}

data class ShareWatermarkPlan(
    val icon: ShareStarburstPlacement,
    val textFontSize: Float,
    val textRect: ShareRect,
) {
    companion object {
        fun fromFfi(w: FfiShareWatermarkPlan): ShareWatermarkPlan = ShareWatermarkPlan(
            icon = ShareStarburstPlacement.fromFfi(w.icon),
            textFontSize = w.textFontSize,
            textRect = ShareRect.fromFfi(w.textRect),
        )
    }
}

data class ShareCardPlan(
    val width: Int,
    val height: Int,
    val padding: Float,
    val contentRect: ShareRect,
    val background: ShareCardBackground,
    val palette: SharePalette,
    val citation: String,
    val header: ShareHeaderPlan,
    val basmallah: ShareBasmallahPlan?,
    val verse: ShareTextBlockPlan,
    val translations: List<ShareTextBlockPlan>,
    val watermark: ShareWatermarkPlan?,
    val backdrop: ShareStarburstPlacement,
    val backdropAlpha: Float,
    val overflow: Boolean,
) {
    companion object {
        fun fromFfi(p: FfiShareCardPlan): ShareCardPlan = ShareCardPlan(
            width = p.width.toInt(),
            height = p.height.toInt(),
            padding = p.padding,
            contentRect = ShareRect.fromFfi(p.contentRect),
            background = ShareCardBackground.fromFfi(p.background),
            palette = SharePalette.fromFfi(p.palette),
            citation = p.citation,
            header = ShareHeaderPlan.fromFfi(p.header),
            basmallah = p.basmallah?.let(ShareBasmallahPlan::fromFfi),
            verse = ShareTextBlockPlan.fromFfi(p.verse),
            translations = p.translations.map(ShareTextBlockPlan::fromFfi),
            watermark = p.watermark?.let(ShareWatermarkPlan::fromFfi),
            backdrop = ShareStarburstPlacement.fromFfi(p.backdrop),
            backdropAlpha = p.backdropAlpha,
            overflow = p.overflow,
        )
    }
}

// ── Inline Share Card Studio Models (`origin/develop` 2-Theme Dynamic-Height 1080px) ───────────

data class StudioCardColors(
    val mode: ShareThemeMode,
    val isDarkMode: Boolean,
    val background: Int,
    val text: Int,
    val secondary: Int,
    val divider: Int,
    val backgroundHex: String,
    val textHex: String,
    val secondaryHex: String,
    val dividerHex: String,
) {
    companion object {
        fun fromFfi(c: FfiStudioCardColors): StudioCardColors = StudioCardColors(
            mode = ShareThemeMode.fromFfi(c.mode),
            isDarkMode = c.isDarkMode,
            background = c.background.toInt(),
            text = c.text.toInt(),
            secondary = c.secondary.toInt(),
            divider = c.divider.toInt(),
            backgroundHex = c.backgroundHex,
            textHex = c.textHex,
            secondaryHex = c.secondaryHex,
            dividerHex = c.dividerHex,
        )
    }
}

data class StudioVerseEntry(
    val surahNumber: Int,
    val verseKey: String,
    val text: String,
    val basmallahText: String? = null,
) {
    fun toFfi(): FfiStudioVerseEntry = FfiStudioVerseEntry(
        surahNumber = surahNumber.coerceIn(1, 114).toUShort(),
        verseKey = verseKey,
        text = text,
        basmallahText = basmallahText,
    )
}

data class StudioVerseTextRun(
    val text: String,
    val letterSpacing: Float,
    val isAyahSpace: Boolean,
) {
    companion object {
        fun fromFfi(r: FfiStudioVerseTextRun): StudioVerseTextRun =
            StudioVerseTextRun(r.text, r.letterSpacing, r.isAyahSpace)
    }
}

data class StudioBasmallahPlan(
    val text: String,
    val fontSize: Float,
    val opentypeBasmFeature: Boolean,
    val rect: ShareRect,
) {
    companion object {
        fun fromFfi(b: FfiStudioBasmallahPlan): StudioBasmallahPlan = StudioBasmallahPlan(
            text = b.text,
            fontSize = b.fontSize,
            opentypeBasmFeature = b.opentypeBasmFeature,
            rect = ShareRect.fromFfi(b.rect),
        )
    }
}

data class StudioSurahSectionPlan(
    val surahNumber: Int,
    val verseKeys: List<String>,
    val dividerChar: String,
    val dividerFontSize: Float,
    val dividerRect: ShareRect,
    val qcfSurahChar: String,
    val nameFontSize: Float,
    val nameRect: ShareRect,
    val nameRecolorSrcIn: Boolean,
    val basmallah: StudioBasmallahPlan?,
    val verseText: String,
    val verseRuns: List<StudioVerseTextRun>,
    val verseFontSize: Float,
    val verseLineHeight: Float,
    val verseRect: ShareRect,
    val verseLines: List<ShareLineBreak>,
) {
    companion object {
        fun fromFfi(s: FfiStudioSurahSectionPlan): StudioSurahSectionPlan = StudioSurahSectionPlan(
            surahNumber = s.surahNumber.toInt(),
            verseKeys = s.verseKeys,
            dividerChar = s.dividerChar,
            dividerFontSize = s.dividerFontSize,
            dividerRect = ShareRect.fromFfi(s.dividerRect),
            qcfSurahChar = s.qcfSurahChar,
            nameFontSize = s.nameFontSize,
            nameRect = ShareRect.fromFfi(s.nameRect),
            nameRecolorSrcIn = s.nameRecolorSrcIn,
            basmallah = s.basmallah?.let(StudioBasmallahPlan::fromFfi),
            verseText = s.verseText,
            verseRuns = s.verseRuns.map(StudioVerseTextRun::fromFfi),
            verseFontSize = s.verseFontSize,
            verseLineHeight = s.verseLineHeight,
            verseRect = ShareRect.fromFfi(s.verseRect),
            verseLines = s.verseLines.map(ShareLineBreak::fromFfi),
        )
    }
}

data class StudioRewayahLabelPlan(
    val text: String,
    val fontSize: Float,
    val rect: ShareRect,
) {
    companion object {
        fun fromFfi(r: FfiStudioRewayahLabelPlan): StudioRewayahLabelPlan =
            StudioRewayahLabelPlan(r.text, r.fontSize, ShareRect.fromFfi(r.rect))
    }
}

data class StudioWatermarkPlan(
    val icon: ShareStarburstPlacement,
    val text: String,
    val textFontSize: Float,
    val textRect: ShareRect,
    val blockHeight: Float,
    val gap: Float,
) {
    companion object {
        fun fromFfi(w: FfiStudioWatermarkPlan): StudioWatermarkPlan = StudioWatermarkPlan(
            icon = ShareStarburstPlacement.fromFfi(w.icon),
            text = w.text,
            textFontSize = w.textFontSize,
            textRect = ShareRect.fromFfi(w.textRect),
            blockHeight = w.blockHeight,
            gap = w.gap,
        )
    }
}

data class StudioShareCardPlan(
    val width: Float,
    val totalHeight: Float,
    val padding: Float,
    val contentWidth: Float,
    val scale: Float,
    val isDarkMode: Boolean,
    val colors: StudioCardColors,
    val sections: List<StudioSurahSectionPlan>,
    val rewayahLabel: StudioRewayahLabelPlan?,
    val watermark: StudioWatermarkPlan?,
) {
    companion object {
        fun fromFfi(p: FfiStudioShareCardPlan): StudioShareCardPlan = StudioShareCardPlan(
            width = p.width,
            totalHeight = p.totalHeight,
            padding = p.padding,
            contentWidth = p.contentWidth,
            scale = p.scale,
            isDarkMode = p.isDarkMode,
            colors = StudioCardColors.fromFfi(p.colors),
            sections = p.sections.map(StudioSurahSectionPlan::fromFfi),
            rewayahLabel = p.rewayahLabel?.let(StudioRewayahLabelPlan::fromFfi),
            watermark = p.watermark?.let(StudioWatermarkPlan::fromFfi),
        )
    }
}

/** Input payload for the dynamic-height 1080px `origin/develop` Inline Share Card Studio. */
data class StudioShareCardInput(
    val verses: List<StudioVerseEntry>,
    val rewayah: RewayahId = RewayahId.HAFS,
    val rewayahShortLabel: String? = null,
    val translation: String? = null,
    val verseRefText: String,
    val linkRefText: String = verseRefText,
    val anchorKey: String? = verses.firstOrNull()?.verseKey,
    val linkSurah: Int = verses.firstOrNull()?.surahNumber ?: 1,
    val linkAyah: Int = parseAyahFromKey(verses.firstOrNull()?.verseKey),
    val digitalKhattFontFilename: String? = null,
) {
    val effectiveRewayahLabel: String?
        get() = rewayahShortLabel ?: if (rewayah == RewayahId.HAFS) null else rewayah.shortLabel

    companion object {
        private fun parseAyahFromKey(key: String?): Int =
            key?.split(':')?.getOrNull(1)?.toIntOrNull()?.coerceAtLeast(1) ?: 1

        /**
         * Converts a [ShareCardContent] into a [StudioShareCardInput] using Rust citation formatting.
         * Preserves every individual [StudioVerseEntry] when [ShareCardContent.verses] is populated.
         */
        fun fromContent(
            content: ShareCardContent,
            rewayah: RewayahId = RewayahId.HAFS,
            rewayahShortLabel: String? = null,
            planner: ShareCardPlanning = RustShareCardBridge,
            digitalKhattFontFilename: String? = null,
        ): StudioShareCardInput {
            val basmallah = if (content.surahNumber == 1 || content.surahNumber == 9) {
                null
            } else {
                content.basmallahText?.trim()?.takeIf { it.isNotEmpty() }
            }
            val verseEntries = if (content.verses.isNotEmpty()) {
                content.verses.mapIndexed { idx, entry ->
                    if (idx == 0 && entry.basmallahText.isNullOrBlank() && basmallah != null &&
                        entry.surahNumber != 1 && entry.surahNumber != 9
                    ) {
                        entry.copy(basmallahText = basmallah)
                    } else {
                        entry
                    }
                }
            } else {
                val verseKey = "${content.surahNumber}:${content.ayahStart}"
                listOf(
                    StudioVerseEntry(
                        surahNumber = content.surahNumber,
                        verseKey = verseKey,
                        text = content.arabicText,
                        basmallahText = basmallah,
                    ),
                )
            }
            val firstEntry = verseEntries.first()
            val lastEntry = verseEntries.last()
            val displayAyahStart = if (content.verses.isNotEmpty()) {
                parseAyahFromKey(firstEntry.verseKey)
            } else {
                content.ayahStart
            }
            val displayAyahEnd = if (content.verses.isNotEmpty()) {
                if (firstEntry.surahNumber == lastEntry.surahNumber) {
                    parseAyahFromKey(lastEntry.verseKey)
                } else {
                    displayAyahStart
                }
            } else {
                content.ayahEnd
            }
            val verseRef = planner.formatCitation(
                surahName = content.surahName,
                surahNumber = content.surahNumber,
                ayahStart = displayAyahStart,
                ayahEnd = displayAyahEnd,
            )
            val linkRef = planner.formatCitation(
                surahName = content.surahName,
                surahNumber = content.surahNumber,
                ayahStart = displayAyahStart,
                ayahEnd = displayAyahStart,
            )
            val joinedTranslation = content.translations
                .map { it.text.trim() }
                .filter { it.isNotEmpty() }
                .joinToString("\n")
                .takeIf { it.isNotEmpty() }
            return StudioShareCardInput(
                verses = verseEntries,
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                translation = joinedTranslation,
                verseRefText = verseRef,
                linkRefText = linkRef,
                anchorKey = firstEntry.verseKey,
                linkSurah = firstEntry.surahNumber,
                linkAyah = displayAyahStart,
                digitalKhattFontFilename = digitalKhattFontFilename,
            )
        }

        /**
         * Off-main-thread hydration helper backed strictly by Rust [BayaanEngine]:
         * - Resolves localized Surah name (Arabic in RTL mode, English otherwise) so callers
         *   passing English fallback metadata never leak English Surah names in Arabic UI
         * - Hydrates rewayah-specific Basmallah when requested
         * - Reads every Hafs verse with its own ayah marker, exactly as the mushaf shows it
         * - Names and reads the verses of another rewayah in its own units (Hafs `2:255` is Warsh
         *   `2:253–254`, Hafs `2:200-201` is Warsh `2:199`), each with exactly its own words and
         *   marker, while links keep the Hafs location of the first shared word.
         */
        fun hydrateOffMain(
            content: ShareCardContent,
            rewayah: RewayahId,
            rewayahShortLabel: String?,
            includeBasmallah: Boolean,
            engine: BayaanEngine?,
            planner: ShareCardPlanning = RustShareCardBridge,
            preferArabicSurahName: Boolean? = null,
        ): Pair<ShareCardContent, StudioShareCardInput> {
            val isArabicUi = preferArabicSurahName
                ?: runCatching { engine?.currentLanguage() == FfiLanguageCode.AR }.getOrDefault(false)
            val resolvedSurahName = resolveLocalizedShareSurahName(
                surahNumber = content.surahNumber,
                rawSurahName = content.surahName,
                isArabicUi = isArabicUi,
                engine = engine,
            )
            val supportsBasm = content.surahNumber != 1 && content.surahNumber != 9
            val resolvedBasm = when {
                !includeBasmallah || !supportsBasm -> content.basmallahText
                !content.basmallahText.isNullOrBlank() -> content.basmallahText
                engine != null -> runCatching {
                    engine.getRewayahBasmalaText(
                        rewayah = rewayah.toFfiRewayah(),
                        surah = content.surahNumber.coerceIn(1, 114).toUShort(),
                    )
                }.getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
                else -> null
            }

            val ffiRewayah = rewayah.toFfiRewayah()
            val hafsStartAyah = content.ayahStart.coerceAtLeast(1)
            val endAyah = content.ayahEnd.coerceAtLeast(hafsStartAyah)
            var hydratedVerses = content.verses
            var resolvedStartAyah = hafsStartAyah
            var resolvedEndAyah = endAyah
            // The web reader behind `app.thebayaan.com/quran/S/A` knows Hafs verses only, so a link
            // names the Hafs location of the first shared word, whatever numbering is displayed.
            var anchorKey = "${content.surahNumber}:$hafsStartAyah"
            var linkAyah = hafsStartAyah

            if (engine != null && content.verses.isEmpty()) {
                if (rewayah == RewayahId.HAFS) {
                    val entries = (hafsStartAyah..endAyah).mapIndexedNotNull { idx, ayah ->
                        val key = FfiVerseKey(content.surahNumber.coerceIn(1, 114).toUShort(), ayah.toUShort())
                        val text = runCatching { engine.getVerseShareText(ffiRewayah, key) }
                            .getOrNull()?.trim()?.takeIf { it.isNotEmpty() }
                            ?: if (endAyah == hafsStartAyah) content.arabicText.trim().takeIf { it.isNotEmpty() } else null
                        text?.let {
                            StudioVerseEntry(
                                surahNumber = content.surahNumber,
                                verseKey = "${content.surahNumber}:$ayah",
                                text = it,
                                basmallahText = if (idx == 0 && supportsBasm) resolvedBasm else null,
                            )
                        }
                    }
                    if (entries.isNotEmpty()) hydratedVerses = entries
                } else {
                    val shared = sharedRewayahVerses(
                        engine = engine,
                        rewayah = rewayah,
                        surahNumber = content.surahNumber,
                        hafsAyahs = hafsStartAyah..endAyah,
                        requestText = content.arabicText,
                    )
                    if (shared.isEmpty()) {
                        return unnumbered(
                            content = content.copy(surahName = resolvedSurahName, basmallahText = resolvedBasm),
                            rewayah = rewayah,
                            rewayahShortLabel = rewayahShortLabel,
                        )
                    }
                    hydratedVerses = shared.mapIndexed { idx, verse ->
                        StudioVerseEntry(
                            surahNumber = verse.surah,
                            verseKey = verse.key,
                            text = verse.text,
                            basmallahText = if (idx == 0 && supportsBasm) resolvedBasm else null,
                        )
                    }
                    resolvedStartAyah = shared.first().ayah
                    resolvedEndAyah = shared.last().ayah
                    anchorKey = shared.first().anchorKey
                    linkAyah = shared.first().anchorAyah
                }
            } else if (engine != null && rewayah != RewayahId.HAFS) {
                // Respect caller-provided verses, but update resolved ayah bounds if keys reflect rewayah units
                resolvedStartAyah = parseAyahFromKey(content.verses.first().verseKey)
                resolvedEndAyah = parseAyahFromKey(content.verses.last().verseKey)
            }

            val joinedArabic = if (hydratedVerses.size > 1) {
                hydratedVerses.joinToString(" ") { planner.addVerseMarker(it.text) }
            } else {
                hydratedVerses.firstOrNull()?.text ?: content.arabicText
            }
            val effectiveContent = content.copy(
                surahName = resolvedSurahName,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedEndAyah,
                arabicText = joinedArabic,
                basmallahText = resolvedBasm,
                verses = hydratedVerses,
                rewayah = rewayah,
            )
            val baseInput = fromContent(
                content = effectiveContent,
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                planner = planner,
            )
            val verseRef = planner.formatCitation(
                surahName = effectiveContent.surahName,
                surahNumber = effectiveContent.surahNumber,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedEndAyah,
            )
            val linkRef = planner.formatCitation(
                surahName = effectiveContent.surahName,
                surahNumber = effectiveContent.surahNumber,
                ayahStart = resolvedStartAyah,
                ayahEnd = resolvedStartAyah,
            )
            val studioInput = baseInput.copy(
                verseRefText = verseRef,
                linkRefText = linkRef,
                anchorKey = anchorKey,
                linkSurah = content.surahNumber,
                linkAyah = linkAyah,
            )
            return effectiveContent to studioInput
        }

        /**
         * A selection whose verses cannot be named in [rewayah] yet (or at all: the Fatiha basmala
         * the Madani and Basri counts leave unnumbered). It has no verses and cites no number, so a
         * Hafs number is never shown under the rewayah's name.
         */
        fun unnumbered(
            content: ShareCardContent,
            rewayah: RewayahId,
            rewayahShortLabel: String?,
        ): Pair<ShareCardContent, StudioShareCardInput> =
            content.copy(arabicText = "", verses = emptyList(), rewayah = rewayah) to StudioShareCardInput(
                verses = emptyList(),
                rewayah = rewayah,
                rewayahShortLabel = rewayahShortLabel,
                verseRefText = content.surahName,
                anchorKey = null,
                linkSurah = content.surahNumber,
            )

        /**
         * The verses of [rewayah] to share for the Hafs verses [hafsAyahs]. When [requestText] ends
         * some of them with their own markers, only those: a long-pressed verse can be part of a
         * Hafs verse (Warsh 2:253 is the start of Hafs 2:255), which the ayah range cannot say.
         */
        private fun sharedRewayahVerses(
            engine: BayaanEngine,
            rewayah: RewayahId,
            surahNumber: Int,
            hafsAyahs: IntRange,
            requestText: String,
        ): List<RewayahVerse> = runCatching {
            val surah = surahNumber.coerceIn(1, 114)
            val surahUnits = engine.rewayahVerseUnitsForSurah(rewayah.toFfiRewayah(), surah.toUShort())
            val touched = RewayahVerseText.selectUnits(
                unitsBySurah = mapOf(surah to surahUnits),
                unitKeys = emptyList(),
                hafsKeys = hafsAyahs.map { "$surah:$it" },
            )
            val marked = RewayahVerseText.markedAyahs(requestText)
            val chosen = touched.filter { it.ayah.toInt() in marked }.ifEmpty { touched }
            val slots = mutableMapOf<String, List<RewayahWordSlot>>()
            chosen.map { unit ->
                RewayahVerseText.toVerse(unit, surahUnits) { hafsKey ->
                    slots.getOrPut(hafsKey) {
                        engine.mushafVerseWords(
                            script = FfiMushafScript.MADANI1421,
                            rewayah = rewayah.toFfiRewayah(),
                            verseKey = FfiVerseKey(surah.toUShort(), parseAyahFromKey(hafsKey).toUShort()),
                        ).map { RewayahWordSlot(it.id.toLong(), it.position.toInt(), it.text) }
                    }
                }
            }.takeIf { verses -> verses.all { it.text.isNotBlank() } }.orEmpty()
        }.getOrDefault(emptyList())
    }
}

internal fun resolveLocalizedShareSurahName(
    surahNumber: Int,
    rawSurahName: String,
    isArabicUi: Boolean,
    engine: BayaanEngine? = null,
): String {
    if (surahNumber !in 1..114) return rawSurahName
    val ffiMeta = engine?.let { runCatching { it.surah(surahNumber.toUShort()) }.getOrNull() }
    val cachedMeta = if (ffiMeta == null) RustQuranMetadata.surahById(surahNumber) else null
    val englishName = ffiMeta?.name ?: cachedMeta?.name
    val arabicName = ffiMeta?.nameArabic ?: cachedMeta?.nameArabic
    val trimmed = rawSurahName.trim()
    val isGenericFallback = trimmed.isEmpty() || trimmed.equals("Surah $surahNumber", ignoreCase = true)
    val matchesEnglishMeta = englishName != null && trimmed.equals(englishName, ignoreCase = true)
    return when {
        isArabicUi && !arabicName.isNullOrBlank() && (isGenericFallback || matchesEnglishMeta) -> arabicName
        !isArabicUi && !englishName.isNullOrBlank() && isGenericFallback -> englishName
        else -> rawSurahName
    }
}

/** Measurement protocol constants shared with Rust `crates/bayaan-hifz/src/share/`. */
object ShareCardMetrics {
    /** Font size (px) at which host `Paint` measures word widths sent into Rust `planShareCard`. */
    const val MEASURE_REF_SIZE: Float = 100f

    /** Export width for `origin/develop` dynamic-height Share Card Studio PNGs (`1080px`). */
    const val STUDIO_EXPORT_WIDTH_PX: Float = 1080f

    /** Curated 2-stop gradient presets whose text contrast/palette are resolved strictly by Rust. */
    val GRADIENT_PRESETS: List<ShareGradientPreset> = listOf(
        ShareGradientPreset(
            id = "dusk",
            label = "Ocean",
            i18nKey = "sheets:ambient.sounds.ocean",
            theme = ShareCardTheme.CustomGradient(
                from = 0xFF1A1030.toInt(),
                to = 0xFF0E3B43.toInt(),
                angleDeg = 135f,
            ),
        ),
        ShareGradientPreset(
            id = "dawn",
            label = "Gold",
            i18nKey = "content:allahHighlight.gold",
            theme = ShareCardTheme.CustomGradient(
                from = 0xFFF5E6C8.toInt(),
                to = 0xFFF0B7A4.toInt(),
                angleDeg = 135f,
            ),
        ),
        ShareGradientPreset(
            id = "forest",
            label = "Forest",
            i18nKey = "sheets:ambient.sounds.forest",
            theme = ShareCardTheme.CustomGradient(
                from = 0xFF0B2B22.toInt(),
                to = 0xFF1F5C46.toInt(),
                angleDeg = 90f,
            ),
        ),
    )

    /** Maps every Rust reading theme ID onto its verified `content:readingThemes.*` i18n key. */
    fun readingThemeI18nKey(themeId: String): String = when (themeId.trim().lowercase()) {
        "default" -> "content:readingThemes.default"
        "parchment" -> "content:readingThemes.parchment"
        "white" -> "content:readingThemes.white"
        "sage" -> "content:readingThemes.sage"
        "rose" -> "content:readingThemes.rose"
        "cool" -> "content:readingThemes.cool"
        "sand" -> "content:readingThemes.sand"
        "dark-default" -> "content:readingThemes.darkDefault"
        "dark-sepia" -> "content:readingThemes.darkSepia"
        "oled" -> "content:readingThemes.oled"
        "dark-sage" -> "content:readingThemes.darkSage"
        "charcoal" -> "content:readingThemes.charcoal"
        "indigo" -> "content:readingThemes.indigo"
        "dark-amber" -> "content:readingThemes.darkAmber"
        else -> "content:readingThemes.$themeId"
    }
}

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
