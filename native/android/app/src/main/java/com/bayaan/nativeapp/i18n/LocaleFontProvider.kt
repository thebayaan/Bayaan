package com.bayaan.nativeapp.i18n

import android.content.res.AssetManager
import android.graphics.Typeface
import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.data.bootstrap.BayaanDataPaths
import com.bayaan.nativeapp.ui.theme.TypographyRules
import com.bayaan.nativeapp.ui.theme.UiFontStrategy
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Production Bayaan typography & font loader for Android Compose and Mushaf Canvas.
 *
 * Loads UI & Mushaf fonts strictly from the single deduplicated font source
 * (`filesDir/bayaan_data/fonts/` with direct APK `assets/fonts/` fallback before extraction
 * completes) — zero duplicate `res/font/` TTF resources in the APK:
 * - **Manrope** (`en` / Latin): `Manrope-{ExtraLight..ExtraBold}.ttf`
 * - **IBM Plex Sans Arabic** (`ar` / Arabic script): `IBMPlexSansArabic-{ExtraLight..Bold}.ttf`
 *   (mapping `ExtraBold` to `Bold`, exact `origin/develop` parity).
 * - **Letter-Spacing Guardrail**: enforces `0.sp` tracking for cursive/Indic scripts driven by
 *   Rust `FfiLanguageConfig.allowsLetterSpacing`.
 * - **Mushaf & QCF V4 Typefaces**: loads Digital Khatt, IndoPak, Uthmanic Hafs, Surah names,
 *   and per-page QCF V4 `.ttf` files (`<filesDir>/qcf-fonts/p{page}-v4.ttf`) into Android [Typeface].
 */
class LocaleFontProvider(
    private val fontsDir: File,
    private val assetManager: AssetManager? = null,
    private val fontFactory: (File, FontWeight) -> Font? = { file, weight ->
        runCatching { Font(file = file, weight = weight) }.getOrNull()
    },
    private val assetFontFactory: (AssetManager, String, FontWeight) -> Font? = { am, path, weight ->
        runCatching {
            am.open(path).close()
            Font(path = path, assetManager = am, weight = weight)
        }.getOrNull()
    },
    private val typefaceFactory: (File) -> Typeface? = { file ->
        runCatching { Typeface.createFromFile(file) }.getOrNull()
    },
    private val assetTypefaceFactory: (AssetManager, String) -> Typeface? = { am, path ->
        runCatching { Typeface.createFromAsset(am, path) }.getOrNull()
    },
) {
    constructor(
        paths: BayaanDataPaths,
        assetManager: AssetManager? = null,
    ) : this(
        fontsDir = paths.fontsDir,
        assetManager = assetManager,
    )

    private val uiFontCache = ConcurrentHashMap<UiFontStrategy, FontFamily>()
    private val fileFontFamilyCache = ConcurrentHashMap<String, FontFamily>()
    private val fileTypefaceCache = ConcurrentHashMap<String, Typeface>()

    /** Returns the Bayaan UI [FontFamily] for [descriptor] (cached per [UiFontStrategy]). */
    fun uiFontFamilyFor(descriptor: LanguageDescriptor): FontFamily =
        uiFontCache.computeIfAbsent(descriptor.uiFontStrategy) { loadUiFontFamily(it) }

    /** Returns the Bayaan UI [FontFamily] for [language] (cached per [UiFontStrategy]). */
    fun uiFontFamilyFor(language: LanguageCode): FontFamily {
        val strategy = TypographyRules.uiFontStrategy(language)
        return uiFontCache.computeIfAbsent(strategy) { loadUiFontFamily(it) }
    }

    /** Returns the exact font filenames expected for [language]'s UI font strategy. */
    fun expectedUiFontFiles(language: LanguageCode): List<String> =
        when (TypographyRules.uiFontStrategy(language)) {
            UiFontStrategy.MANROPE -> MANROPE_WEIGHT_SPECS.map { it.first }
            UiFontStrategy.PLEX_SANS_ARABIC -> PLEX_ARABIC_WEIGHT_SPECS.map { it.first }.distinct()
            UiFontStrategy.SYSTEM -> emptyList()
        }

    /**
     * Enforces Bayaan's script-safety guardrail: scripts with cursive joining or vowel matras
     * strictly receive `0.sp` letter spacing.
     */
    fun uiLetterSpacing(value: TextUnit, descriptor: LanguageDescriptor): TextUnit =
        TypographyRules.letterSpacing(descriptor.allowsLetterSpacing, value)

    fun uiLetterSpacing(value: TextUnit, language: LanguageCode): TextUnit =
        TypographyRules.letterSpacing(language, value)

    /**
     * Builds the Material 3 [Typography] matching Bayaan's Manrope / IBM Plex Sans Arabic scale,
     * weight hierarchy, active locale font family, and script-safe letter spacing.
     */
    fun buildTypographyFor(
        language: LanguageCode,
        descriptor: LanguageDescriptor = LanguageDescriptor.fallbackFor(language),
    ): Typography {
        val family = uiFontFamilyFor(descriptor)
        val allowsTracking = descriptor.allowsLetterSpacing
        val titleSpacing = if (allowsTracking) 0.15.sp else 0.sp
        val bodySpacing = if (allowsTracking) 0.25.sp else 0.sp
        val labelSpacing = if (allowsTracking) 0.4.sp else 0.sp

        return Typography(
            displaySmall = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Bold,
                fontSize = 30.sp,
                lineHeight = 38.sp,
                letterSpacing = 0.sp,
            ),
            headlineMedium = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Bold,
                fontSize = 24.sp,
                lineHeight = 32.sp,
                letterSpacing = 0.sp,
            ),
            headlineSmall = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.SemiBold,
                fontSize = 20.sp,
                lineHeight = 28.sp,
                letterSpacing = 0.sp,
            ),
            titleLarge = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.SemiBold,
                fontSize = 18.sp,
                lineHeight = 24.sp,
                letterSpacing = titleSpacing,
            ),
            titleMedium = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.SemiBold,
                fontSize = 16.sp,
                lineHeight = 22.sp,
                letterSpacing = titleSpacing,
            ),
            titleSmall = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.SemiBold,
                fontSize = 14.sp,
                lineHeight = 20.sp,
                letterSpacing = titleSpacing,
            ),
            bodyLarge = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Normal,
                fontSize = 16.sp,
                lineHeight = 24.sp,
                letterSpacing = bodySpacing,
            ),
            bodyMedium = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Medium,
                fontSize = 14.sp,
                lineHeight = 20.sp,
                letterSpacing = bodySpacing,
            ),
            bodySmall = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Normal,
                fontSize = 12.sp,
                lineHeight = 16.sp,
                letterSpacing = bodySpacing,
            ),
            labelLarge = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.SemiBold,
                fontSize = 14.sp,
                lineHeight = 20.sp,
                letterSpacing = labelSpacing,
            ),
            labelMedium = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Medium,
                fontSize = 12.sp,
                lineHeight = 16.sp,
                letterSpacing = labelSpacing,
            ),
            labelSmall = TextStyle(
                fontFamily = family,
                fontWeight = FontWeight.Medium,
                fontSize = 10.sp,
                lineHeight = 14.sp,
                letterSpacing = labelSpacing,
            ),
        )
    }

    /** Loads the Compose [FontFamily] for rendering Quranic verses in [script]. */
    fun mushafFontFamilyFor(script: MushafScript): FontFamily {
        val candidates = mushafFontCandidates(script)
        for (filename in candidates) {
            val loaded = loadSingleFileFontFamily(filename)
            if (loaded != null) return loaded
        }
        return FontFamily.Serif
    }

    /** Loads an Android [Typeface] for hardware-accelerated `MushafCanvas` drawing. */
    fun mushafTypefaceFor(script: MushafScript): Typeface {
        val candidates = mushafFontCandidates(script)
        for (filename in candidates) {
            val loaded = loadSingleFileTypeface(filename)
            if (loaded != null) return loaded
        }
        return Typeface.SERIF ?: Typeface.DEFAULT
    }

    /** Loads an Android [Typeface] directly from an explicit font file (e.g. patched QCF V4 `.ttf`). */
    fun loadTypefaceFromFile(file: File): Typeface? {
        if (!file.isFile || file.length() <= 0L) return null
        return typefaceFactory(file)
    }

    /** Loads the Surah name calligraphy [Typeface] (`surah-name-v4.ttf` / `surah_names.ttf`). */
    fun surahNameTypeface(): Typeface {
        for (filename in SURAH_NAME_FONT_CANDIDATES) {
            val loaded = loadSingleFileTypeface(filename)
            if (loaded != null) return loaded
        }
        return Typeface.SERIF ?: Typeface.DEFAULT
    }

    /** Clears in-memory font caches (e.g. after asset bootstrap extraction or QCF font updates). */
    fun invalidateCaches() {
        uiFontCache.clear()
        fileFontFamilyCache.clear()
        fileTypefaceCache.clear()
    }

    private fun loadUiFontFamily(strategy: UiFontStrategy): FontFamily = when (strategy) {
        UiFontStrategy.SYSTEM -> FontFamily.SansSerif
        UiFontStrategy.MANROPE -> buildMultiWeightFamily(MANROPE_WEIGHT_SPECS)
        UiFontStrategy.PLEX_SANS_ARABIC -> buildMultiWeightFamily(PLEX_ARABIC_WEIGHT_SPECS)
    }

    private fun buildMultiWeightFamily(specs: List<Pair<String, FontWeight>>): FontFamily {
        val loadedFonts = specs.mapNotNull { (filename, weight) ->
            val extracted = File(fontsDir, filename)
            if (extracted.isFile && extracted.length() > 0L) {
                fontFactory(extracted, weight)
            } else {
                assetManager?.let { am -> assetFontFactory(am, "fonts/$filename", weight) }
            }
        }
        return if (loadedFonts.isNotEmpty()) FontFamily(loadedFonts) else FontFamily.SansSerif
    }

    private fun loadSingleFileFontFamily(filename: String): FontFamily? {
        fileFontFamilyCache[filename]?.let { return it }
        val extracted = File(fontsDir, filename)
        val font = if (extracted.isFile && extracted.length() > 0L) {
            fontFactory(extracted, FontWeight.Normal)
        } else {
            assetManager?.let { am -> assetFontFactory(am, "fonts/$filename", FontWeight.Normal) }
        } ?: return null
        val family = FontFamily(font)
        fileFontFamilyCache[filename] = family
        return family
    }

    private fun loadSingleFileTypeface(filename: String): Typeface? {
        fileTypefaceCache[filename]?.let { return it }
        val extracted = File(fontsDir, filename)
        val typeface = if (extracted.isFile && extracted.length() > 0L) {
            typefaceFactory(extracted)
        } else {
            assetManager?.let { am -> assetTypefaceFactory(am, "fonts/$filename") }
        } ?: return null
        fileTypefaceCache[filename] = typeface
        return typeface
    }

    private fun mushafFontCandidates(script: MushafScript): List<String> = when (script) {
        MushafScript.MADANI_1405 -> listOf(
            "DigitalKhattQuranicV1.otf",
            "DigitalKhattFont.otf",
            "UthmanicHafs1Ver18.ttf",
        )
        MushafScript.INDO_PAK -> listOf(
            "DigitalKhattIndoPak.otf",
            "ScheherazadeNew-Regular.ttf",
            "UthmanicHafs1Ver18.ttf",
        )
        MushafScript.MADANI_1421,
        MushafScript.MADANI_1441,
        MushafScript.QCF_V1,
        MushafScript.QCF_V2,
        -> listOf(
            "DigitalKhattFont.otf",
            "UthmanicHafs1Ver18.ttf",
            "Uthmani.otf",
            "ScheherazadeNew-Regular.ttf",
        )
    }

    companion object {
        private val MANROPE_WEIGHT_SPECS: List<Pair<String, FontWeight>> = listOf(
            "Manrope-ExtraLight.ttf" to FontWeight.ExtraLight,
            "Manrope-Light.ttf" to FontWeight.Light,
            "Manrope-Regular.ttf" to FontWeight.Normal,
            "Manrope-Medium.ttf" to FontWeight.Medium,
            "Manrope-SemiBold.ttf" to FontWeight.SemiBold,
            "Manrope-Bold.ttf" to FontWeight.Bold,
            "Manrope-ExtraBold.ttf" to FontWeight.ExtraBold,
        )

        // IBM Plex Sans Arabic has no ExtraBold weight; map ExtraBold to Bold (exact `origin/develop` parity).
        private val PLEX_ARABIC_WEIGHT_SPECS: List<Pair<String, FontWeight>> = listOf(
            "IBMPlexSansArabic-ExtraLight.ttf" to FontWeight.ExtraLight,
            "IBMPlexSansArabic-Light.ttf" to FontWeight.Light,
            "IBMPlexSansArabic-Regular.ttf" to FontWeight.Normal,
            "IBMPlexSansArabic-Medium.ttf" to FontWeight.Medium,
            "IBMPlexSansArabic-SemiBold.ttf" to FontWeight.SemiBold,
            "IBMPlexSansArabic-Bold.ttf" to FontWeight.Bold,
            "IBMPlexSansArabic-Bold.ttf" to FontWeight.ExtraBold,
        )

        private val SURAH_NAME_FONT_CANDIDATES: List<String> = listOf(
            "surah-name-v4.ttf",
            "surah-name-v2.ttf",
            "surah_names_2.ttf",
            "surah_names.ttf",
        )
    }
}
