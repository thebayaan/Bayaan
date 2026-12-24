package com.bayaan.nativeapp.share

import android.content.Context
import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import android.util.Log
import androidx.core.graphics.PathParser
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiStudioHostMetrics
import com.bayaan.core.ffi.FfiStudioShareCardRequest
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

/** One translation shown under the verse on aspect-ratio Share Cards. */
data class ShareTranslation(
    val text: String,
    /** Optional translator / edition name (metadata for callers). */
    val label: String? = null,
)

/**
 * Verse payload rendered on a fixed-aspect (`1:1` / `9:16` / `16:9`) or inline Share Card.
 * Field signatures are preserved for `MainActivity` and A2 `VerseActionsSheet` compatibility.
 */
data class ShareCardContent(
    val surahNumber: Int,
    /** Display name used in the citation, e.g. `Al-Baqarah`. */
    val surahName: String,
    val ayahStart: Int,
    /** Inclusive; `<= ayahStart` means a single verse. */
    val ayahEnd: Int,
    val arabicText: String,
    val translations: List<ShareTranslation> = emptyList(),
    /** Optional Basmallah line drawn above the verse (ignored for Surahs 1 & 9). */
    val basmallahText: String? = null,
    /** Optional per-verse entries preserving multi-verse ranges & cross-surah selections. */
    val verses: List<StudioVerseEntry> = emptyList(),
    /** The rewayah of the text, whose numbering [ayahStart], [ayahEnd] and [verses] use. */
    val rewayah: RewayahId = RewayahId.HAFS,
)

/** Rendering options for fixed-aspect Share Cards (`planShareCard`). */
data class ShareCardOptions(
    val aspect: ShareAspect = ShareAspect.SQUARE,
    val theme: ShareCardTheme = ShareCardTheme.Classic(ShareThemeMode.LIGHT),
    val showTranslations: Boolean = true,
    val showBasmallah: Boolean = false,
    val showWatermark: Boolean = true,
    val watermarkText: String = "made with Bayaan",
    /** Name of a rewayah other than Hafs, printed after the citation. */
    val rewayahLabel: String? = null,
    /** Digital Khatt / UthmanicHafs typeface; null uses [typefaces] or [Typeface.SERIF]. */
    val arabicTypeface: Typeface? = null,
    /** Manrope / IBM Plex Sans Arabic typeface for citation, translations, watermark. */
    val latinTypeface: Typeface? = null,
    /** Optional full font bundle loaded via [ShareCardTypefaces.load]. */
    val typefaces: ShareCardTypefaceSet? = null,
    /** `1f` = full 1080px export; preview sheet can pass a lower scale for memory efficiency. */
    val outputScale: Float = 1f,
)

/** Rendering options for the `origin/develop` dynamic-height `1080px` Inline Share Card Studio. */
data class StudioShareCardOptions(
    val canvasWidthPx: Float = ShareCardMetrics.STUDIO_EXPORT_WIDTH_PX,
    val isDarkMode: Boolean = false,
    val showBasmallah: Boolean = false,
    val showWatermark: Boolean = true,
    val watermarkText: String = "made with Bayaan",
    val typefaces: ShareCardTypefaceSet? = null,
    val engine: BayaanEngine? = null,
    val script: MushafScript? = null,
)

/** Complete set of real bundled Android [Typeface] handles used by [ShareCardRenderer]. */
data class ShareCardTypefaceSet(
    val arabicVerse: Typeface,
    val basmallah: Typeface,
    val quranCommon: Typeface?,
    val surahNameQcf: Typeface?,
    val uiRegular: Typeface,
    val uiSemiBold: Typeface,
    val resolvedArabicFontName: String,
)

/**
 * Loads real bundled Bayaan fonts (`DigitalKhattFont.otf`, `DigitalKhattQuranicV1.otf`,
 * `DigitalKhattIndoPak.otf`, `quran-common.ttf`, `surah-name-qcf.ttf`, `Manrope-*.ttf`,
 * `IBMPlexSansArabic-*.ttf`) from `<filesDir>/bayaan_data/fonts/` with APK `assets/fonts/`
 * fallback so Canvas Share Cards never fall back to Roboto when staged assets are present.
 */
object ShareCardTypefaces {
    private val cache = ConcurrentHashMap<String, Typeface>()

    fun load(
        context: Context,
        rewayah: RewayahId = RewayahId.HAFS,
        script: MushafScript? = null,
        engine: BayaanEngine? = null,
        preferArabicUi: Boolean = false,
        planner: ShareCardPlanning = RustShareCardBridge,
    ): ShareCardTypefaceSet {
        val appContext = context.applicationContext ?: context
        val primaryArabicFilename = planner.studioFontFilename(
            engine = engine,
            rewayah = rewayah,
            script = script,
        )
        val arabicCandidates = listOf(
            primaryArabicFilename,
            "DigitalKhattFont.otf",
            "UthmanicHafs1Ver18.ttf",
            "ScheherazadeNew-Regular.ttf",
        ).distinct()

        val (arabicFace, resolvedArabicName) = loadFirst(appContext, arabicCandidates)
            ?: (Typeface.SERIF to "system_serif")
        val basmallahFace = loadFirst(
            appContext,
            listOf(primaryArabicFilename, "DigitalKhattFont.otf", "UthmanicHafs1Ver18.ttf").distinct(),
        )?.first ?: arabicFace
        val quranCommon = loadFirst(appContext, listOf("quran-common.ttf"))?.first
        val surahNameQcf = loadFirst(appContext, listOf("surah-name-qcf.ttf"))?.first

        val uiRegularCandidates = if (preferArabicUi) {
            listOf("IBMPlexSansArabic-Regular.ttf", "Manrope-Regular.ttf")
        } else {
            listOf("Manrope-Regular.ttf", "IBMPlexSansArabic-Regular.ttf")
        }
        val uiSemiBoldCandidates = if (preferArabicUi) {
            listOf("IBMPlexSansArabic-SemiBold.ttf", "IBMPlexSansArabic-Bold.ttf", "Manrope-SemiBold.ttf")
        } else {
            listOf("Manrope-SemiBold.ttf", "Manrope-Bold.ttf", "IBMPlexSansArabic-SemiBold.ttf")
        }

        val uiRegular = loadFirst(appContext, uiRegularCandidates)?.first ?: Typeface.SANS_SERIF
        val uiSemiBold = loadFirst(appContext, uiSemiBoldCandidates)?.first ?: uiRegular

        return ShareCardTypefaceSet(
            arabicVerse = arabicFace,
            basmallah = basmallahFace,
            quranCommon = quranCommon,
            surahNameQcf = surahNameQcf,
            uiRegular = uiRegular,
            uiSemiBold = uiSemiBold,
            resolvedArabicFontName = resolvedArabicName,
        )
    }

    fun clearCache() {
        cache.clear()
    }

    private fun loadFirst(context: Context, filenames: List<String>): Pair<Typeface, String>? {
        val fontsDir = File(context.filesDir, "bayaan_data/fonts")
        for (name in filenames) {
            val cacheKey = "${fontsDir.absolutePath}:$name"
            cache[cacheKey]?.let { return it to name }

            val extracted = File(fontsDir, name)
            val loaded = when {
                extracted.isFile && extracted.length() > 0L ->
                    runCatching { Typeface.createFromFile(extracted) }.getOrNull()
                else -> loadFromAssets(context.assets, name)
            }
            if (loaded != null) {
                cache[cacheKey] = loaded
                return loaded to name
            }
        }
        return null
    }

    private fun loadFromAssets(assets: AssetManager, filename: String): Typeface? {
        val assetPaths = listOf(
            "fonts/$filename",
            "mushaf/$filename",
            "mushaf/digitalkhatt/$filename",
        )
        for (path in assetPaths) {
            val tf = runCatching { Typeface.createFromAsset(assets, path) }.getOrNull()
            if (tf != null) return tf
        }
        return null
    }
}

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

    // ── Fixed-Aspect Drawing (`planShareCard`) ────────────────────────────────

    private fun drawAspectCard(
        canvas: Canvas,
        plan: ShareCardPlan,
        verseWords: List<String>,
        basmallahText: String,
        translationWords: List<List<String>>,
        watermarkText: String,
        rewayahLabel: String?,
        arabicFace: Typeface,
        basmallahFace: Typeface,
        latinFace: Typeface,
        latinBoldFace: Typeface,
    ) {
        val w = plan.width.toFloat()
        val h = plan.height.toFloat()
        val palette = plan.palette
        val centerX = plan.contentRect.x + plan.contentRect.width / 2f

        drawBackground(canvas, plan.background, w, h)

        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val starburst = starburstPath()

        if (starburst != null && plan.backdrop.scale > 0f) {
            fill.color = palette.secondary
            fill.alpha = (plan.backdropAlpha.coerceIn(0f, 1f) * 255f).roundToInt()
            drawStarburst(canvas, starburst, plan.backdrop, fill)
        }

        // Header: citation + rule.
        val citationPaint = newPaint(latinBoldFace).apply {
            color = palette.secondary
            textSize = plan.header.citationFontSize
            textAlign = Paint.Align.CENTER
        }
        val citation = aspectCitation(plan.citation, rewayahLabel)
        val citationWidth = citationPaint.measureText(citation)
        if (citationWidth > plan.contentRect.width) {
            citationPaint.textSize *= plan.contentRect.width / citationWidth
        }
        drawLine(canvas, citation, plan.header.citationRect, citationPaint, centerX)

        fill.color = palette.divider
        fill.alpha = 255
        val rule = plan.header.ruleRect
        canvas.drawRect(rule.x, rule.y, rule.right, rule.bottom, fill)

        plan.basmallah?.let { b ->
            if (basmallahText.isNotEmpty()) {
                val basmPaint = newTextPaint(basmallahFace, b.fontSize).apply {
                    color = palette.text
                    fontFeatureSettings = BASMALLAH_FEATURE_SETTINGS
                }
                drawRtlCenteredLine(
                    canvas = canvas,
                    text = basmallahText,
                    paint = basmPaint,
                    centerX = centerX,
                    topY = b.rect.y,
                    targetLineHeightPx = b.rect.height,
                    layoutWidthPx = plan.width,
                )
            }
        }

        val arabicTextPaint = newTextPaint(arabicFace, plan.verse.fontSize).apply {
            color = palette.text
        }
        drawRtlArabicBlock(
            canvas = canvas,
            block = plan.verse,
            words = verseWords,
            paint = arabicTextPaint,
            centerX = centerX,
            layoutWidthPx = plan.width,
        )

        val translationPaint = newPaint(latinFace).apply {
            color = palette.text
            alpha = 217 // ~85% secondary body ink
            textAlign = Paint.Align.CENTER
        }
        plan.translations.forEachIndexed { i, block ->
            val words = translationWords.getOrNull(i) ?: return@forEachIndexed
            translationPaint.textSize = block.fontSize
            drawBlock(canvas, block, words, translationPaint, centerX)
        }

        plan.watermark?.let { wm ->
            if (starburst != null) {
                fill.color = palette.secondary
                fill.alpha = 255
                drawStarburst(canvas, starburst, wm.icon, fill)
            }
            val wmPaint = newPaint(latinBoldFace).apply {
                color = palette.secondary
                textSize = wm.textFontSize
                textAlign = Paint.Align.LEFT
            }
            canvas.drawText(watermarkText, wm.textRect.x, baselineIn(wm.textRect, wmPaint), wmPaint)
        }
    }

    // ── Inline Studio Drawing (`planStudioShareCard`) ─────────────────────────

    private fun drawStudioCard(
        canvas: Canvas,
        plan: StudioShareCardPlan,
        arabicFace: Typeface,
        basmallahFace: Typeface,
        quranCommonFace: Typeface?,
        surahNameQcfFace: Typeface?,
        uiSemiBoldFace: Typeface,
    ) {
        val colors = plan.colors
        val centerX = plan.padding + plan.contentWidth / 2f
        val contentWidthInt = max(1, ceil(plan.contentWidth.toDouble()).toInt())

        // Exact `#f4f3ec` light / `#050b10` dark solid fill — NO backdrop starburst.
        canvas.drawColor(colors.background)

        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
        val starburst = starburstPath()

        for (section in plan.sections) {
            // 1. Ornamental Surah Divider (`U+E000` in `quran-common.ttf`) or clean hairline fallback.
            if (quranCommonFace != null && section.dividerChar.isNotEmpty()) {
                val dividerPaint = newPaint(quranCommonFace).apply {
                    color = colors.divider
                    textSize = section.dividerFontSize
                    textAlign = Paint.Align.CENTER
                }
                drawLine(canvas, section.dividerChar, section.dividerRect, dividerPaint, centerX)
            } else {
                val rulePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = colors.divider
                    alpha = 90
                    strokeWidth = max(1.5f, 2f * plan.scale)
                    style = Paint.Style.STROKE
                }
                val topY = section.dividerRect.y + 4f * plan.scale
                val botY = section.dividerRect.bottom - 4f * plan.scale
                canvas.drawLine(section.dividerRect.x, topY, section.dividerRect.right, topY, rulePaint)
                canvas.drawLine(section.dividerRect.x, botY, section.dividerRect.right, botY, rulePaint)
            }

            // 2. Calligraphic Surah Name (`SurahNameQCF`, recolored via SRC_IN for dark/light ink).
            if (surahNameQcfFace != null && section.qcfSurahChar.isNotEmpty()) {
                val namePaint = newPaint(surahNameQcfFace).apply {
                    color = colors.text
                    textSize = section.nameFontSize
                    textAlign = Paint.Align.CENTER
                    if (section.nameRecolorSrcIn) {
                        colorFilter = PorterDuffColorFilter(colors.text, PorterDuff.Mode.SRC_IN)
                    }
                }
                drawLine(canvas, section.qcfSurahChar, section.nameRect, namePaint, centerX)
            } else {
                val fallbackSurah = com.bayaan.nativeapp.core.RustQuranMetadata.surahById(section.surahNumber)
                val label = fallbackSurah?.nameArabic ?: fallbackSurah?.name ?: "Surah ${section.surahNumber}"
                val namePaint = newPaint(arabicFace).apply {
                    color = colors.text
                    textSize = section.nameFontSize * 0.72f
                    textAlign = Paint.Align.CENTER
                }
                drawLine(canvas, label, section.nameRect, namePaint, centerX)
            }

            // 3. Rewayah-aware Basmallah (OpenType `basm = 1`, skipped on Surahs 1 & 9 by Rust).
            section.basmallah?.let { basm ->
                val basmPaint = newTextPaint(basmallahFace, basm.fontSize).apply {
                    color = colors.text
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
                canvas.save()
                canvas.translate(basm.rect.x, basm.rect.y)
                basmLayout.draw(canvas)
                canvas.restore()
            }

            // 4. RTL DigitalKhatt Verse Runs (with ayah-adjacent widened space runs).
            if (section.verseText.isNotEmpty()) {
                val verseLayout = buildStudioVerseLayout(
                    section = section,
                    arabicFace = arabicFace,
                    color = colors.text,
                    widthPx = contentWidthInt,
                )
                canvas.save()
                canvas.translate(section.verseRect.x, section.verseRect.y)
                verseLayout.draw(canvas)
                canvas.restore()
            }
        }

        // 5. Non-Hafs Rewayah Disclosure Label directly above the watermark.
        plan.rewayahLabel?.let { label ->
            val labelPaint = newPaint(uiSemiBoldFace).apply {
                color = colors.secondary
                textSize = label.fontSize
                textAlign = Paint.Align.CENTER
            }
            drawLine(canvas, label.text, label.rect, labelPaint, centerX)
        }

        // 6. Centered Starburst + Localized Watermark.
        plan.watermark?.let { wm ->
            if (starburst != null) {
                fill.color = colors.secondary
                fill.alpha = 255
                drawStarburst(canvas, starburst, wm.icon, fill)
            }
            val wmPaint = newPaint(uiSemiBoldFace).apply {
                color = colors.secondary
                textSize = wm.textFontSize
                textAlign = Paint.Align.LEFT
            }
            canvas.drawText(wm.text, wm.textRect.x, baselineIn(wm.textRect, wmPaint), wmPaint)
        }
    }

    private fun buildStudioVerseLayout(
        section: StudioSurahSectionPlan,
        arabicFace: Typeface,
        color: Int,
        widthPx: Int,
    ): StaticLayout {
        val paint = newTextPaint(arabicFace, section.verseFontSize).apply {
            this.color = color
        }
        val spannable = SpannableStringBuilder()
        val fontSize = section.verseFontSize.coerceAtLeast(1f)
        if (section.verseRuns.isNotEmpty()) {
            for (i in section.verseRuns.indices) {
                val run = section.verseRuns[i]
                val nextRun = section.verseRuns.getOrNull(i + 1)
                val precedesMedallion = run.isAyahSpace && nextRun?.text?.startsWith('\u06DD') == true
                val runText = if (precedesMedallion) {
                    "\u00A0"
                } else {
                    normalizeDigitalKhattStopMarks(run.text)
                }
                val start = spannable.length
                spannable.append(runText)
                if (run.isAyahSpace && run.letterSpacing > 0f && !precedesMedallion) {
                    val emSpacing = run.letterSpacing / fontSize
                    spannable.setSpan(
                        AyahSpaceLetterSpacingSpan(emSpacing),
                        start,
                        spannable.length,
                        Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                    )
                }
            }
        } else {
            spannable.append(glueAyahMedallions(normalizeDigitalKhattStopMarks(section.verseText)))
        }
        return buildRtlStaticLayout(
            text = spannable,
            paint = paint,
            widthPx = widthPx,
            targetLineHeightPx = section.verseLineHeight,
        )
    }

    private fun buildRtlStaticLayout(
        text: CharSequence,
        paint: TextPaint,
        widthPx: Int,
        targetLineHeightPx: Float,
    ): StaticLayout {
        val fm = paint.fontMetrics
        val naturalHeight = (fm.descent - fm.ascent).coerceAtLeast(1f)
        val extraSpacing = (targetLineHeightPx - naturalHeight).coerceAtLeast(0f)
        return StaticLayout.Builder
            .obtain(text, 0, text.length, paint, max(1, widthPx))
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setIncludePad(false)
            .setLineSpacing(extraSpacing, 1f)
            .build()
    }

    // ── Shared Primitives ─────────────────────────────────────────────────────

    private fun drawBackground(canvas: Canvas, background: ShareCardBackground, w: Float, h: Float) {
        when (background) {
            is ShareCardBackground.Solid -> canvas.drawColor(background.color)
            is ShareCardBackground.Linear -> {
                val rad = Math.toRadians(background.angleDeg.toDouble())
                val dx = cos(rad).toFloat()
                val dy = sin(rad).toFloat()
                val half = (abs(w * dx) + abs(h * dy)) / 2f
                val cx = w / 2f
                val cy = h / 2f
                val paint = Paint(Paint.ANTI_ALIAS_FLAG)
                paint.shader = LinearGradient(
                    cx - dx * half,
                    cy - dy * half,
                    cx + dx * half,
                    cy + dy * half,
                    background.from,
                    background.to,
                    Shader.TileMode.CLAMP,
                )
                canvas.drawRect(0f, 0f, w, h, paint)
            }
        }
    }

    private fun drawStarburst(
        canvas: Canvas,
        path: Path,
        placement: ShareStarburstPlacement,
        paint: Paint,
    ) {
        canvas.save()
        canvas.translate(placement.x, placement.y)
        canvas.scale(placement.scale, placement.scale)
        canvas.drawPath(path, paint)
        canvas.restore()
    }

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

    private fun drawRtlArabicBlock(
        canvas: Canvas,
        block: ShareTextBlockPlan,
        words: List<String>,
        paint: TextPaint,
        centerX: Float,
        layoutWidthPx: Int,
    ) {
        for ((i, line) in block.lines.withIndex()) {
            val from = min(line.start, words.size)
            val to = min(line.end, words.size)
            if (to <= from) continue
            val text = words.subList(from, to).joinToString(" ")
            val top = block.rect.y + i * block.lineHeight
            drawRtlCenteredLine(
                canvas = canvas,
                text = text,
                paint = paint,
                centerX = centerX,
                topY = top,
                targetLineHeightPx = block.lineHeight,
                layoutWidthPx = layoutWidthPx,
            )
        }
    }

    private fun drawRtlCenteredLine(
        canvas: Canvas,
        text: String,
        paint: TextPaint,
        centerX: Float,
        topY: Float,
        targetLineHeightPx: Float,
        layoutWidthPx: Int,
    ) {
        val width = max(1, layoutWidthPx)
        val layout = StaticLayout.Builder
            .obtain(text, 0, text.length, paint, width)
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setIncludePad(false)
            .build()
        val verticalOffset = ((targetLineHeightPx - layout.height) / 2f).coerceAtLeast(0f)
        canvas.save()
        canvas.translate(centerX - width / 2f, topY + verticalOffset)
        layout.draw(canvas)
        canvas.restore()
    }

    private fun drawBlock(
        canvas: Canvas,
        block: ShareTextBlockPlan,
        words: List<String>,
        paint: Paint,
        centerX: Float,
    ) {
        val fm = paint.fontMetrics
        for ((i, line) in block.lines.withIndex()) {
            val from = min(line.start, words.size)
            val to = min(line.end, words.size)
            if (to <= from) continue
            val text = words.subList(from, to).joinToString(" ")
            val top = block.rect.y + i * block.lineHeight
            val baseline = top + (block.lineHeight - (fm.descent - fm.ascent)) / 2f - fm.ascent
            canvas.drawText(text, centerX, baseline, paint)
        }
    }

    private fun drawLine(
        canvas: Canvas,
        text: String,
        rect: ShareRect,
        paint: Paint,
        centerX: Float,
    ) {
        canvas.drawText(text, centerX, baselineIn(rect, paint), paint)
    }

    private fun baselineIn(rect: ShareRect, paint: Paint): Float {
        val fm = paint.fontMetrics
        return rect.y + (rect.height - (fm.descent - fm.ascent)) / 2f - fm.ascent
    }

    private fun measureFontHeight(paint: Paint): Float {
        val fm = paint.fontMetrics
        return (fm.descent - fm.ascent).coerceAtLeast(paint.textSize)
    }

    private fun newPaint(face: Typeface): Paint =
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            typeface = face
            style = Paint.Style.FILL
        }

    private fun newTextPaint(face: Typeface, textSizePx: Float): TextPaint =
        TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            typeface = face
            style = Paint.Style.FILL
            textSize = textSizePx
        }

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

    private fun starburstPath(): Path? {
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

    private class AyahSpaceLetterSpacingSpan(private val letterSpacingEm: Float) : MetricAffectingSpan() {
        override fun updateDrawState(tp: TextPaint) {
            tp.letterSpacing = letterSpacingEm
        }

        override fun updateMeasureState(tp: TextPaint) {
            tp.letterSpacing = letterSpacingEm
        }
    }

    companion object {
        private const val BASMALLAH_FEATURE_SETTINGS = "'basm' 1"
        private const val ORNAMENT_DIVIDER_CHAR = "\uE000"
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
