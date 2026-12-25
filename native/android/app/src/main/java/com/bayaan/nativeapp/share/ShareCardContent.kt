package com.bayaan.nativeapp.share

import android.graphics.Typeface
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId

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
