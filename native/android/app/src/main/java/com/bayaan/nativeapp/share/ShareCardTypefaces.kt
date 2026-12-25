package com.bayaan.nativeapp.share

import android.content.Context
import android.content.res.AssetManager
import android.graphics.Typeface
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.study.indoPakTypeface
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Loads real bundled Bayaan fonts (`DigitalKhattFont.otf`, `DigitalKhattQuranicV1.otf`,
 * `DigitalKhattIndoPak.otf`, `quran-common.ttf`, `surah-name-qcf.ttf`, `Manrope-*.ttf`,
 * `IBMPlexSansArabic-*.ttf`) from `<filesDir>/bayaan_data/fonts/` with APK `assets/fonts/`
 * fallback so Canvas Share Cards never fall back to Roboto when staged assets are present.
 */
object ShareCardTypefaces {
    private const val INDO_PAK_FONT = "DigitalKhattIndoPak.otf"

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
                    // With the marks this font lacks, as on the page.
                    (if (name == INDO_PAK_FONT) indoPakTypeface(fontsDir) else null)
                        ?: runCatching { Typeface.createFromFile(extracted) }.getOrNull()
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
