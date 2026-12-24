package com.bayaan.nativeapp.share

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
