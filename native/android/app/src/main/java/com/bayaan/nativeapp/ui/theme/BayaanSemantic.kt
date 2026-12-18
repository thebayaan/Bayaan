package com.bayaan.nativeapp.ui.theme

import androidx.compose.ui.graphics.Color

/** Mushaf semantic overlays exposed once for every screen (Tajweed, Allah highlight, annotations, Hifz heat). */
object BayaanSemantic {
    // ── Verse highlights & persistent bookmark tint (`types/verse-annotations.ts`) ──────────
    val HighlightYellow = Color(red = 255, green = 243, blue = 176, alpha = (0.3f * 255f).toInt())
    val HighlightGreen = Color(red = 184, green = 240, blue = 192, alpha = (0.3f * 255f).toInt())
    val HighlightBlue = Color(red = 176, green = 212, blue = 255, alpha = (0.3f * 255f).toInt())
    val HighlightOrange = Color(red = 255, green = 212, blue = 176, alpha = (0.3f * 255f).toInt())
    val HighlightPurple = Color(red = 212, green = 176, blue = 255, alpha = (0.3f * 255f).toInt())

    /** The 5 verse-highlight swatches in production order. */
    val HighlightSwatches: List<Color> =
        listOf(HighlightYellow, HighlightGreen, HighlightBlue, HighlightOrange, HighlightPurple)

    /** `BOOKMARK_HIGHLIGHT_COLOR = rgba(64, 190, 190, 0.34)` – dedicated teal bookmark tint. */
    val BookmarkHighlight = Color(red = 64, green = 190, blue = 190, alpha = (0.34f * 255f).toInt())

    /** `REWAYAH_DIFF_BACKGROUND = rgba(255, 107, 53, 0.3)`. */
    val RewayahDiffBackground = Color(red = 255, green = 107, blue = 53, alpha = (0.3f * 255f).toInt())

    // ── Hifz ─────────────────────────────────────────────────────────────────────────────────
    /** `HIFZ_ACCENT_TEAL`. */
    val HifzAccentTeal = rgb(0x0D9488)

    // ── Allah-name highlight (`constants/mushafAllahHighlight.ts`) ───────────────────────────
    enum class AllahHighlight(val id: String, val light: Color, val dark: Color) {
        Gold("gold", rgb(0xA86A00), rgb(0xF6C453)),
        Emerald("emerald", rgb(0x1F7A52), rgb(0x68D391)),
        Blue("blue", rgb(0x2B6CB0), rgb(0x63B3ED)),
        Rose("rose", rgb(0xC05669), rgb(0xFC8181));

        fun color(isDark: Boolean): Color = if (isDark) dark else light

        companion object {
            fun fromId(id: String?): AllahHighlight = entries.firstOrNull { it.id == id } ?: Gold
        }
    }

    // ── Hifz heat tiers (`constants/hifzColors.ts`) ──────────────────────────────────────────
    enum class HeatTier(
        val lightForeground: Color,
        val darkForeground: Color,
        val lightMushafInk: Color,
        val lightBandAlpha: Float,
        val darkBandAlpha: Float,
    ) {
        Red(rgb(0xB91C1C), rgb(0xFF6B6B), rgb(0xD32F2F), 0.20f, 0.26f),
        Orange(rgb(0x9A4407), rgb(0xF59E0B), rgb(0xC2590A), 0.18f, 0.24f),
        Yellow(rgb(0x785600), rgb(0xEAB308), rgb(0x9A7200), 0.18f, 0.22f),
        Green(rgb(0x0D6B47), rgb(0x34D399), rgb(0x158056), 0.14f, 0.18f);

        fun foreground(isDark: Boolean): Color = if (isDark) darkForeground else lightForeground
        fun band(isDark: Boolean): Color =
            foreground(isDark).copy(alpha = if (isDark) darkBandAlpha else lightBandAlpha)
    }

    /** 5-step Hifz Studio activity heatmap ink alphas (`getHifzStudioColors`). */
    fun hifzHeatmapAlphas(isDark: Boolean): List<Float> =
        if (isDark) listOf(0.07f, 0.20f, 0.40f, 0.68f, 0.95f) else listOf(0.06f, 0.18f, 0.38f, 0.65f, 0.92f)

    // ── Adhkar broad tags (`constants/adhkarColors.ts`) ──────────────────────────────────────
    val AdhkarBroadTags: Map<String, Color> = mapOf(
        "daily" to rgb(0x4F46E5),
        "prayer" to rgb(0x059669),
        "protection" to rgb(0x7C3AED),
        "health" to rgb(0x10B981),
        "travel" to rgb(0xF59E0B),
        "food" to rgb(0xEF4444),
        "social" to rgb(0xEC4899),
        "nature" to rgb(0x06B6D4),
        "spiritual" to rgb(0x8B5CF6),
        "home" to rgb(0xF97316),
        "clothing" to rgb(0x6366F1),
        "general" to rgb(0x6B7280),
    )
}

/** Tajweed rule colors (`constants/tajweedColors.ts`) with the production dark-mode transform. */
object TajweedPalette {
    private val light: Map<String, Color> = buildMap {
        put("madda_necessary", rgb(0xBF0100))
        listOf("madda_obligatory_mottasel", "madda_obligatory_monfasel").forEach { put(it, rgb(0xFF3EAE)) }
        put("madda_permissible", rgb(0xF47215))
        listOf("madda_normal", "custom-alef-maksora").forEach { put(it, rgb(0xC38A07)) }
        listOf("ghunnah", "idgham_ghunnah", "idgham_shafawi", "ikhafa", "ikhafa_shafawi", "iqlab")
            .forEach { put(it, rgb(0x0CBF71)) }
        put("qalaqah", rgb(0x57CFFF))
        listOf("tafkhim", "idgham_mutajanisayn", "idgham_mutaqaribayn", "idgham_wo_ghunnah")
            .forEach { put(it, rgb(0x0088C7)) }
        listOf("slnt", "ham_wasl", "laam_shamsiyah").forEach { put(it, rgb(0xAAAAAA)) }
        put("silah", rgb(0x8A4FFF))
    }

    /** All known rule keys. */
    val ruleKeys: Set<String> get() = light.keys

    /** Light-theme hex for [rule], or null when unknown. */
    fun lightColor(rule: String): Color? = light[rule]

    /** Colour for [rule]; dark themes lighten by +30% lightness and +10% saturation (HSL, clamped). */
    fun color(rule: String, isDark: Boolean): Color? {
        val base = light[rule] ?: return null
        return if (isDark) darkTransform(base) else base
    }

    internal fun darkTransform(color: Color): Color {
        val r = color.red
        val g = color.green
        val b = color.blue
        val max = maxOf(r, g, b)
        val min = minOf(r, g, b)
        val delta = max - min
        var l = (max + min) / 2f
        var s = if (delta == 0f) 0f else delta / (1f - kotlin.math.abs(2f * l - 1f))
        var h = when {
            delta == 0f -> 0f
            max == r -> 60f * (((g - b) / delta) % 6f)
            max == g -> 60f * (((b - r) / delta) + 2f)
            else -> 60f * (((r - g) / delta) + 4f)
        }
        if (h < 0f) h += 360f
        l = (l + 0.30f).coerceIn(0f, 1f)
        s = (s + 0.10f).coerceIn(0f, 1f)
        val c = (1f - kotlin.math.abs(2f * l - 1f)) * s
        val x = c * (1f - kotlin.math.abs((h / 60f) % 2f - 1f))
        val m = l - c / 2f
        val (rp, gp, bp) = when {
            h < 60f -> Triple(c, x, 0f)
            h < 120f -> Triple(x, c, 0f)
            h < 180f -> Triple(0f, c, x)
            h < 240f -> Triple(0f, x, c)
            h < 300f -> Triple(x, 0f, c)
            else -> Triple(c, 0f, x)
        }
        return Color(
            red = (rp + m).coerceIn(0f, 1f),
            green = (gp + m).coerceIn(0f, 1f),
            blue = (bp + m).coerceIn(0f, 1f),
            alpha = 1f,
        )
    }
}
