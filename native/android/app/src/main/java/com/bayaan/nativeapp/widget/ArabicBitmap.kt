package com.bayaan.nativeapp.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.TextUtils
import com.bayaan.nativeapp.ui.mushaf.FontCopies
import java.io.File
import kotlin.math.max
import kotlin.math.min

/**
 * Crisp real-font Arabic bitmap renderer for Android Jetpack Glance / RemoteViews.
 *
 * Glance `Text` cannot bind custom `Typeface` assets, so Arabic Quran verses, dhikr copy,
 * and calligraphic Surah glyphs are shaped with HarfBuzz via [StaticLayout] into ARGB_8888
 * bitmaps using Bayaan's real bundled fonts (`DigitalKhattFont.otf`,
 * `ScheherazadeNew-Regular.ttf`, `surah-name-qcf.ttf`, `surah_names.ttf`).
 *
 * Resolves fonts from `<filesDir>/bayaan_data/<fontAsset>` (extracted by `AssetBootstrapManager`
 * and staged in Robolectric/Roborazzi tests) before falling back to APK `assets/<fontAsset>`.
 */
object ArabicBitmap {
    const val QURAN_FONT = "fonts/DigitalKhattFont.otf"
    const val DHIKR_FONT = "fonts/ScheherazadeNew-Regular.ttf"
    const val SURAH_NAMES_FONT = "fonts/surah_names.ttf"
    const val SURAH_QCF_FONT = "fonts/surah-name-qcf.ttf"

    private const val STEP_PX = 2f
    private val typefaces = HashMap<String, Typeface>()

    private val FALLBACK_CANDIDATES: Map<String, List<String>> = mapOf(
        QURAN_FONT to listOf(
            "fonts/DigitalKhattFont.otf",
            "fonts/DigitalKhattQuranicV1.otf",
            "fonts/UthmanicHafs1Ver18.ttf",
            "fonts/ScheherazadeNew-Regular.ttf",
        ),
        DHIKR_FONT to listOf(
            "fonts/ScheherazadeNew-Regular.ttf",
            "fonts/IBMPlexSansArabic-Regular.ttf",
            "fonts/DigitalKhattFont.otf",
        ),
        SURAH_QCF_FONT to listOf(
            "fonts/surah-name-qcf.ttf",
            "fonts/surah-name-v4.ttf",
            "fonts/surah_names.ttf",
        ),
        SURAH_NAMES_FONT to listOf(
            "fonts/surah_names.ttf",
            "fonts/surah-name-qcf.ttf",
        ),
    )

    fun clearCache() {
        synchronized(typefaces) {
            typefaces.clear()
        }
    }

    /** Loads and caches the real bundled [Typeface] for [fontAsset]. */
    fun loadTypeface(context: Context, fontAsset: String): Typeface? = synchronized(typefaces) {
        typefaces[fontAsset]?.let { return it }
        val candidates = FALLBACK_CANDIDATES[fontAsset] ?: listOf(fontAsset)
        val appContext = context.applicationContext ?: context
        for (candidate in candidates) {
            val extractedFile = File(appContext.filesDir, "bayaan_data/$candidate")
            if (extractedFile.isFile && extractedFile.length() > 0L) {
                val fromFile = FontCopies.fromFile(appContext, extractedFile)
                if (fromFile != null) {
                    typefaces[fontAsset] = fromFile
                    return fromFile
                }
            }
            val fromAsset = FontCopies.fromAsset(appContext, candidate)
            if (fromAsset != null) {
                typefaces[fontAsset] = fromAsset
                return fromAsset
            }
        }
        null
    }

    /** Whether all of [text] fits into the given room at [textPx]. */
    fun fitsWhole(context: Context, text: String, fontAsset: String, widthPx: Int, heightPx: Int, textPx: Float): Boolean {
        val face = loadTypeface(context, fontAsset) ?: return true
        val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
            typeface = face
            textSize = textPx
        }
        return StaticLayout.Builder.obtain(text, 0, text.length, paint, widthPx)
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setIncludePad(true)
            .build().height <= heightPx
    }

    /**
     * Shrinks text size from [maxTextPx] toward [minTextPx] in 2px steps until [text] fits
     * within [widthPx] × [maxHeightPx] without ellipsis; ellipsizes cleanly at [minTextPx].
     * When [wholeLines] is true, drops lines rather than slicing a bottom line mid-glyph.
     */
    fun render(
        context: Context,
        text: String,
        fontAsset: String,
        widthPx: Int,
        maxHeightPx: Int,
        maxTextPx: Float,
        minTextPx: Float,
        color: Int,
        center: Boolean,
        maxLines: Int,
        wholeLines: Boolean = false,
    ): Bitmap? {
        if (text.isBlank() || widthPx <= 0 || maxHeightPx <= 0 || maxLines <= 0) return null
        val face = loadTypeface(context, fontAsset) ?: return null
        val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
            typeface = face
            this.color = color
        }
        val alignment = if (center) Layout.Alignment.ALIGN_CENTER else Layout.Alignment.ALIGN_NORMAL

        fun layoutAt(px: Float, lines: Int = maxLines): StaticLayout {
            paint.textSize = px
            return StaticLayout.Builder.obtain(text, 0, text.length, paint, widthPx)
                .setAlignment(alignment)
                .setTextDirection(TextDirectionHeuristics.RTL)
                .setMaxLines(lines)
                .setEllipsize(TextUtils.TruncateAt.END)
                .setIncludePad(true)
                .build()
        }

        val fittedPx = largestFitting(maxTextPx, minTextPx, STEP_PX) { px ->
            val layout = layoutAt(px)
            layout.height <= maxHeightPx && layout.getEllipsisCount(layout.lineCount - 1) == 0
        }
        var layout = layoutAt(fittedPx)
        var lines = layout.lineCount
        while (wholeLines && layout.height > maxHeightPx && lines > 1) {
            lines -= 1
            layout = layoutAt(fittedPx, lines)
        }
        val raw = Bitmap.createBitmap(
            widthPx,
            layout.height.coerceIn(1, maxHeightPx),
            Bitmap.Config.ARGB_8888,
        )
        raw.density = context.resources.displayMetrics.densityDpi
        layout.draw(Canvas(raw))
        return trimVerticalTransparentPadding(raw, verticalMarginPx = 4)
    }

    /**
     * Renders a single calligraphic Surah glyph (`surah-name-qcf.ttf` / `surah_names.ttf`)
     * proportionally scaled to exact ink bounds inside [widthPx] × [heightPx], centered both
     * horizontally and vertically with zero `StaticLayout` ellipsis truncation (`"..."`).
     */
    fun renderGlyph(
        context: Context,
        glyph: String,
        fontAsset: String,
        widthPx: Int,
        heightPx: Int,
        color: Int,
    ): Bitmap? {
        if (glyph.isBlank() || widthPx <= 0 || heightPx <= 0) return null
        val face = loadTypeface(context, fontAsset) ?: return null
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            typeface = face
            this.color = color
            textAlign = Paint.Align.LEFT
            textSize = 100f
        }
        val bounds = Rect()
        paint.getTextBounds(glyph, 0, glyph.length, bounds)
        val refW = max(bounds.width().toFloat(), paint.measureText(glyph)).coerceAtLeast(1f)
        val refH = max(bounds.height().toFloat(), 1f)
        val padPx = max(2f, min(widthPx, heightPx) * 0.04f)
        val availW = (widthPx - padPx * 2f).coerceAtLeast(1f)
        val availH = (heightPx - padPx * 2f).coerceAtLeast(1f)
        paint.textSize = (100f * min(availW / refW, availH / refH)).coerceAtLeast(6f)
        paint.getTextBounds(glyph, 0, glyph.length, bounds)

        val drawX = if (bounds.width() > 0) {
            (widthPx - bounds.width()) * 0.5f - bounds.left
        } else {
            (widthPx - paint.measureText(glyph)) * 0.5f
        }
        val drawY = if (bounds.height() > 0) {
            (heightPx - bounds.height()) * 0.5f - bounds.top
        } else {
            val fm = paint.fontMetrics
            (heightPx - (fm.ascent + fm.descent)) * 0.5f
        }
        val bmp = Bitmap.createBitmap(widthPx, heightPx, Bitmap.Config.ARGB_8888)
        bmp.density = context.resources.displayMetrics.densityDpi
        Canvas(bmp).drawText(glyph, drawX, drawY, paint)
        return bmp
    }

    /**
     * Trims excess transparent top/bottom padding introduced by tall OpenType OS/2 ascent metrics
     * (e.g., `DigitalKhattFont.otf`) while preserving full bitmap width, density, and a small
     * vertical breathing margin so verses center cleanly inside Glance cards.
     */
    private fun trimVerticalTransparentPadding(src: Bitmap, verticalMarginPx: Int): Bitmap {
        val w = src.width
        val h = src.height
        if (w <= 0 || h <= 2) return src
        val row = IntArray(w)
        var topInk = -1
        for (y in 0 until h) {
            src.getPixels(row, 0, w, 0, y, w, 1)
            for (x in 0 until w) {
                if ((row[x] ushr 24) != 0) {
                    topInk = y
                    break
                }
            }
            if (topInk >= 0) break
        }
        if (topInk < 0) return src
        var bottomInk = topInk
        for (y in h - 1 downTo topInk) {
            src.getPixels(row, 0, w, 0, y, w, 1)
            var found = false
            for (x in 0 until w) {
                if ((row[x] ushr 24) != 0) {
                    bottomInk = y
                    found = true
                    break
                }
            }
            if (found) break
        }
        val cropTop = (topInk - verticalMarginPx).coerceAtLeast(0)
        val cropBottom = (bottomInk + verticalMarginPx).coerceAtMost(h - 1)
        val cropHeight = cropBottom - cropTop + 1
        if (cropTop == 0 && cropHeight == h) return src
        val trimmed = Bitmap.createBitmap(src, 0, cropTop, w, cropHeight)
        trimmed.density = src.density
        src.recycle()
        return trimmed
    }

    /** Largest font size from [maxPx] down to [minPx] in [stepPx] increments satisfying [fits]. */
    internal fun largestFitting(
        maxPx: Float,
        minPx: Float,
        stepPx: Float,
        fits: (Float) -> Boolean,
    ): Float {
        if (stepPx <= 0f || maxPx <= minPx) return minPx
        var px = maxPx
        while (px > minPx) {
            if (fits(px)) return px
            px -= stepPx
        }
        return minPx
    }
}
