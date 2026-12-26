package com.bayaan.nativeapp.share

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
