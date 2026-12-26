package com.bayaan.nativeapp.share

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.util.Log
import androidx.core.graphics.PathParser
import com.bayaan.core.ffi.FfiStudioHostMetrics
import com.bayaan.core.ffi.FfiStudioShareCardRequest
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.File
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Renders Rust-planned Share Cards onto an `android.graphics.Bitmap` off the main thread.
 *
 * ZERO layout, theme, color, wrapping, or starburst math lives here — all geometry & palette
 * computation is delegated strictly to Rust (`planShareCard` / `planStudioShareCard` /
 * `shareStarburstPathData`) through [planner].
 */
class ShareCardRenderer(
    private val planner: ShareCardPlanning = RustShareCardBridge,
) {
    private val starburstLock = Any()
    @Volatile
    private var cachedStarburstPathData: String? = null
    @Volatile
    private var cachedStarburstPath: Path? = null

    /**
     * Plans via Rust `planShareCard` and draws a fixed-aspect (`1:1` / `9:16` / `16:9`) Share Card.
     * Returns `(plan, bitmap)` or `null` when content is empty or allocation fails.
     */
    fun renderPlanAndBitmap(
        content: ShareCardContent,
        options: ShareCardOptions,
    ): Pair<ShareCardPlan, Bitmap>? {
        // Another rewayah's text carries its own markers: a verse without one does not end there.
        val numbersMissingMarkers = content.rewayah == RewayahId.HAFS
        val markedArabic = if (content.verses.size > 1) {
            content.verses.joinToString(" ") { entry ->
                val ayahNum = entry.verseKey.substringAfter(':', "").toIntOrNull()
                    ?.takeIf { numbersMissingMarkers }
                ensureVerseMarker(entry.text.trim(), ayahNum)
            }
        } else {
            val singleAyah = if (numbersMissingMarkers && content.ayahStart > 0 && content.ayahEnd <= content.ayahStart) {
                content.ayahStart
            } else {
                null
            }
            ensureVerseMarker(content.arabicText.trim(), singleAyah)
        }
        val verseWords = splitWords(markedArabic)
        if (verseWords.isEmpty()) return null

        val arabicFace = options.arabicTypeface
            ?: options.typefaces?.arabicVerse
            ?: Typeface.SERIF
        val basmallahFace = options.typefaces?.basmallah ?: arabicFace
        val latinFace = options.latinTypeface
            ?: options.typefaces?.uiRegular
            ?: Typeface.SANS_SERIF
        val latinBoldFace = options.latinTypeface
            ?: options.typefaces?.uiSemiBold
            ?: latinFace

        val measurePaint = newPaint(arabicFace).apply {
            textSize = ShareCardMetrics.MEASURE_REF_SIZE
        }
        val verseMeasure = measure(verseWords, measurePaint)

        val allowBasmallah = options.showBasmallah &&
            content.surahNumber != 1 &&
            content.surahNumber != 9
        val basmallahText = if (allowBasmallah) content.basmallahText?.trim().orEmpty() else ""
        val basmallahWidth = if (basmallahText.isEmpty()) {
            0f
        } else {
            val basmPaint = newPaint(basmallahFace).apply {
                textSize = ShareCardMetrics.MEASURE_REF_SIZE
                fontFeatureSettings = BASMALLAH_FEATURE_SETTINGS
            }
            basmPaint.measureText(basmallahText)
        }

        val translationWords: List<List<String>> = if (options.showTranslations) {
            content.translations.map { splitWords(it.text) }.filter { it.isNotEmpty() }
        } else {
            emptyList()
        }
        measurePaint.typeface = latinFace
        val translationMeasures = translationWords.map { measure(it, measurePaint) }

        measurePaint.typeface = latinBoldFace
        val surahNameWidth = measurePaint.measureText(content.surahName.trim())
        val watermarkWidth = if (options.showWatermark) {
            measurePaint.measureText(options.watermarkText)
        } else {
            0f
        }

        val plan = planner.planCard(
            ShareCardRequest(
                aspect = options.aspect,
                theme = options.theme,
                surahNumber = content.surahNumber,
                surahName = content.surahName,
                ayahStart = content.ayahStart,
                ayahEnd = content.ayahEnd,
                verse = verseMeasure,
                translations = translationMeasures,
                basmallahWidth = basmallahWidth,
                surahNameWidth = surahNameWidth,
                showWatermark = options.showWatermark,
                watermarkTextWidth = watermarkWidth,
            ),
        )

        val scale = if (options.outputScale.isFinite() && options.outputScale > 0f) {
            options.outputScale
        } else {
            1f
        }
        val bitmapW = max(1, (plan.width * scale).roundToInt())
        val bitmapH = max(1, (plan.height * scale).roundToInt())
        val bitmap = allocateBitmap(bitmapW, bitmapH) ?: return null

        try {
            val canvas = Canvas(bitmap)
            canvas.scale(bitmapW.toFloat() / plan.width, bitmapH.toFloat() / plan.height)
            drawAspectCard(
                canvas = canvas,
                plan = plan,
                verseWords = verseWords,
                basmallahText = basmallahText,
                translationWords = translationWords,
                watermarkText = options.watermarkText,
                rewayahLabel = options.rewayahLabel,
                arabicFace = arabicFace,
                basmallahFace = basmallahFace,
                latinFace = latinFace,
                latinBoldFace = latinBoldFace,
            )
        } catch (e: RuntimeException) {
            Log.w("ShareCardRenderer", "renderPlanAndBitmap drawAspectCard failed", e)
            bitmap.recycle()
            return null
        }
        return plan to bitmap
    }

    /** Convenience returning just the rendered fixed-aspect [Bitmap]. */
    fun render(content: ShareCardContent, options: ShareCardOptions): Bitmap? =
        renderPlanAndBitmap(content, options)?.second

    /**
     * Plans via Rust `planStudioShareCard` / `planStudioShareCardForRewayah` (2-pass host font
     * measurement) and renders a crisp `1080px`-wide (or preview-scaled) dynamic-height PNG
     * matching `origin/develop` Share Card Studio (`#f4f3ec` light / `#050b10` dark).
     */
    fun renderStudioPlanAndBitmap(
        input: StudioShareCardInput,
        options: StudioShareCardOptions,
    ): Pair<StudioShareCardPlan, Bitmap>? {
        val nonEmptyVerses = input.verses.filter { it.text.trim().isNotEmpty() }
        if (nonEmptyVerses.isEmpty()) return null

        val faces = options.typefaces
        val arabicFace = faces?.arabicVerse ?: Typeface.SERIF
        val basmallahFace = faces?.basmallah ?: arabicFace
        val quranCommonFace = faces?.quranCommon
        val surahNameQcfFace = faces?.surahNameQcf
        val uiSemiBoldFace = faces?.uiSemiBold ?: faces?.uiRegular ?: Typeface.SANS_SERIF

        val targetWidth = if (options.canvasWidthPx.isFinite() && options.canvasWidthPx > 0f) {
            options.canvasWidthPx
        } else {
            ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX
        }

        val dividerWidthAt100 = if (quranCommonFace != null) {
            newPaint(quranCommonFace).apply {
                textSize = ShareCardMetrics.MEASURE_REF_SIZE
            }.measureText(ORNAMENT_DIVIDER_CHAR)
        } else {
            0f
        }

        val baseRequest = FfiStudioShareCardRequest(
            verses = nonEmptyVerses.map { entry ->
                entry.copy(text = normalizeDigitalKhattStopMarks(entry.text)).toFfi()
            },
            canvasWidth = targetWidth,
            isDarkMode = options.isDarkMode,
            showWatermark = options.showWatermark,
            showBasmallah = options.showBasmallah,
            rewayahSlug = input.rewayah.canonicalSlug,
            rewayahShortLabel = input.effectiveRewayahLabel,
            watermarkText = options.watermarkText,
            metrics = FfiStudioHostMetrics(
                dividerGlyphWidthAt100 = dividerWidthAt100,
                dividerHeight = 0f,
                nameHeight = 0f,
                sectionBasmallahHeights = emptyList(),
                sectionVerseHeights = emptyList(),
                sectionVerseMeasures = emptyList(),
                rewayahLabelHeight = 0f,
                watermarkTextWidth = 0f,
                watermarkTextHeight = 0f,
            ),
        )

        // Pass 1: let Rust compute exact font sizes, surah grouping, U+06DD verse markers & runs.
        val probePlan = planner.planStudioCard(
            request = baseRequest,
            engine = options.engine,
            rewayah = input.rewayah,
        )
        val firstSection = probePlan.sections.firstOrNull() ?: return null
        val contentWidthInt = max(1, ceil(probePlan.contentWidth.toDouble()).toInt())

        // Measure real Android TextPaint / StaticLayout heights from Pass 1 sizes.
        val dividerHeight = if (quranCommonFace != null) {
            measureFontHeight(newPaint(quranCommonFace).apply { textSize = firstSection.dividerFontSize })
        } else {
            firstSection.dividerFontSize * 0.45f
        }

        val nameHeight = if (surahNameQcfFace != null) {
            measureFontHeight(newPaint(surahNameQcfFace).apply { textSize = firstSection.nameFontSize })
        } else {
            measureFontHeight(newPaint(arabicFace).apply { textSize = firstSection.nameFontSize })
        }

        val refArabicPaint = newPaint(arabicFace).apply { textSize = ShareCardMetrics.MEASURE_REF_SIZE }
        val sectionBasmallahHeights = ArrayList<Float>(probePlan.sections.size)
        val sectionVerseHeights = ArrayList<Float>(probePlan.sections.size)
        val sectionVerseMeasures = ArrayList<com.bayaan.core.ffi.FfiShareTextMeasure>(probePlan.sections.size)

        for (section in probePlan.sections) {
            val basmH = section.basmallah?.let { basm ->
                val basmPaint = newTextPaint(basmallahFace, basm.fontSize).apply {
                    if (basm.opentypeBasmFeature) {
                        fontFeatureSettings = BASMALLAH_FEATURE_SETTINGS
                    }
                }
                val basmLayout = buildRtlStaticLayout(
                    text = basm.text,
                    paint = basmPaint,
                    widthPx = contentWidthInt,
                    targetLineHeightPx = basm.fontSize * 1.45f,
                )
                basmLayout.height.toFloat()
            } ?: 0f
            sectionBasmallahHeights.add(basmH)

            val sectionWords = splitWords(glueAyahMedallions(normalizeDigitalKhattStopMarks(section.verseText)))
            sectionVerseMeasures.add(measure(sectionWords, refArabicPaint).toFfi())

            val verseLayout = buildStudioVerseLayout(
                section = section,
                arabicFace = arabicFace,
                color = probePlan.colors.text,
                widthPx = contentWidthInt,
            )
            sectionVerseHeights.add(verseLayout.height.toFloat().coerceAtLeast(section.verseLineHeight))
        }

        val rewayahLabelHeight = probePlan.rewayahLabel?.let { label ->
            measureFontHeight(newPaint(uiSemiBoldFace).apply { textSize = label.fontSize }) * 1.25f
        } ?: 0f

        var watermarkTextWidth = 0f
        var watermarkTextHeight = 0f
        probePlan.watermark?.let { wm ->
            val wmPaint = newPaint(uiSemiBoldFace).apply { textSize = wm.textFontSize }
            watermarkTextWidth = wmPaint.measureText(wm.text)
            watermarkTextHeight = measureFontHeight(wmPaint)
        }

        // Pass 2: final authoritative geometry strictly from Rust using real host metrics.
        val finalRequest = baseRequest.copy(
            metrics = FfiStudioHostMetrics(
                dividerGlyphWidthAt100 = dividerWidthAt100,
                dividerHeight = dividerHeight,
                nameHeight = nameHeight,
                sectionBasmallahHeights = sectionBasmallahHeights,
                sectionVerseHeights = sectionVerseHeights,
                sectionVerseMeasures = sectionVerseMeasures,
                rewayahLabelHeight = rewayahLabelHeight,
                watermarkTextWidth = watermarkTextWidth,
                watermarkTextHeight = watermarkTextHeight,
            ),
        )
        val finalPlan = planner.planStudioCard(
            request = finalRequest,
            engine = options.engine,
            rewayah = input.rewayah,
        )

        val bitmapW = max(1, finalPlan.width.roundToInt())
        val bitmapH = max(1, ceil(finalPlan.totalHeight.toDouble()).toInt())
        val bitmap = allocateBitmap(bitmapW, bitmapH) ?: return null

        try {
            val canvas = Canvas(bitmap)
            drawStudioCard(
                canvas = canvas,
                plan = finalPlan,
                arabicFace = arabicFace,
                basmallahFace = basmallahFace,
                quranCommonFace = quranCommonFace,
                surahNameQcfFace = surahNameQcfFace,
                uiSemiBoldFace = uiSemiBoldFace,
            )
        } catch (e: RuntimeException) {
            Log.w("ShareCardRenderer", "renderPlanAndBitmap drawAspectCard failed", e)
            bitmap.recycle()
            return null
        }

        return finalPlan to bitmap
    }

    /** Convenience returning just the rendered `origin/develop` Inline Studio [Bitmap]. */
    fun renderStudio(
        input: StudioShareCardInput,
        options: StudioShareCardOptions,
    ): Bitmap? = renderStudioPlanAndBitmap(input, options)?.second

    private fun ensureVerseMarker(raw: String, ayahNumber: Int?): String {
        val normalized = normalizeDigitalKhattStopMarks(raw)
        if (normalized.isEmpty()) return normalized
        val hasMedallionOrTrailingDigit = normalized.contains('\u06DD') ||
            (normalized.lastOrNull()?.let { it in '\u0660'..'\u0669' } == true)
        val withDigits = if (!hasMedallionOrTrailingDigit && ayahNumber != null && ayahNumber > 0) {
            "$normalized ${toArabicIndicDigits(ayahNumber)}"
        } else {
            normalized
        }
        return glueAyahMedallions(planner.addVerseMarker(withDigits))
    }

    private fun toArabicIndicDigits(value: Int): String =
        value.toString().map { ch ->
            if (ch in '0'..'9') ('\u0660'.code + (ch - '0')).toChar() else ch
        }.joinToString("")

    private fun measure(words: List<String>, paint: Paint): ShareTextMeasure =
        ShareTextMeasure(
            wordWidths = words.map { paint.measureText(it) },
            spaceWidth = paint.measureText(" "),
        )

    private fun allocateBitmap(width: Int, height: Int): Bitmap? = try {
        Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    } catch (_: OutOfMemoryError) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }

    internal fun starburstPath(): Path? {
        val pathData = runCatching { planner.starburstPathData() }.getOrNull() ?: return null
        if (cachedStarburstPathData == pathData && cachedStarburstPath != null) {
            return cachedStarburstPath
        }
        return synchronized(starburstLock) {
            if (cachedStarburstPathData == pathData && cachedStarburstPath != null) {
                cachedStarburstPath
            } else {
                val parsed = runCatching { PathParser.createPathFromPathData(pathData) }.getOrNull()
                cachedStarburstPathData = pathData
                cachedStarburstPath = parsed
                parsed
            }
        }
    }

    companion object {
        internal const val BASMALLAH_FEATURE_SETTINGS = "'basm' 1"
        internal const val ORNAMENT_DIVIDER_CHAR = "\uE000"
        private val whitespace = Regex("[ \\t\\n\\r]+")
        private val stopMarkWhitespace = Regex("\\s+([\\u06D6-\\u06DC])")
        private val ayahMedallionSpace = Regex(" (?=\\u06DD)")

        /**
         * Strips whitespace before DigitalKhatt combining Quranic pause marks (`U+06D6..U+06DC`,
         * GDEF Mark class with `advance = 0`) so HarfBuzz anchors them cleanly above the
         * preceding letter instead of colliding at baseline height.
         */
        internal fun normalizeDigitalKhattStopMarks(text: String): String =
            if (text.isEmpty()) text else text.replace(stopMarkWhitespace, "$1")

        /** Replaces ordinary breakable space immediately before `U+06DD` with NBSP (`U+00A0`). */
        internal fun glueAyahMedallions(text: String): String =
            if (text.isEmpty()) text else text.replace(ayahMedallionSpace, "\u00A0")

        /** Every card of another rewayah says which one: its numbers can name other Hafs verses. */
        internal fun aspectCitation(citation: String, rewayahLabel: String?): String =
            if (rewayahLabel.isNullOrBlank()) citation else "$citation · $rewayahLabel"

        internal fun splitWords(text: String): List<String> =
            normalizeDigitalKhattStopMarks(text).trim().split(whitespace).filter { it.isNotEmpty() }

        /** Loads a font file from app storage; falls back to [Typeface.SERIF]. */
        fun loadTypefaceFromFile(path: String?): Typeface {
            if (path.isNullOrBlank()) return Typeface.SERIF
            return try {
                val file = File(path)
                if (file.isFile) Typeface.createFromFile(file) else Typeface.SERIF
            } catch (_: RuntimeException) {
                Typeface.SERIF
            }
        }

        /** Loads a bundled font asset; falls back to [Typeface.SERIF]. */
        fun loadTypefaceFromAsset(assets: AssetManager, assetPath: String): Typeface =
            try {
                Typeface.createFromAsset(assets, assetPath)
            } catch (_: RuntimeException) {
                Typeface.SERIF
            }
    }
}
