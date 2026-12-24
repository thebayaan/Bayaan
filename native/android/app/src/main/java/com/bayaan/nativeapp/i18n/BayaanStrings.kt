package com.bayaan.nativeapp.i18n

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.LayoutDirection
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey

/** Resolution delegate backing [BayaanStrings] — implemented strictly by Rust `bayaan-i18n`. */
interface StringResolver {
    fun translate(key: String): String
    fun translateWith(key: String, params: Map<String, String>): String
    fun translatePlural(key: String, count: Long, params: Map<String, String>): String
    fun formatNumber(value: Long): String
    fun localizeDigits(text: String): String = text.replace(Regex("[0-9]")) { formatNumber(it.value.toLong()) }
}

/**
 * Immutable Compose-stable string & formatting accessor delivered via [LocalBayaanStrings].
 *
 * Delegates 100% of lookup, interpolation, CLDR pluralization, and number formatting to Rust
 * `bayaan-i18n` (`en`/`ar` bundles). Zero Kotlin JSON tables or CLDR logic exist.
 */
@Immutable
class BayaanStrings(
    val language: LanguageCode,
    val descriptor: LanguageDescriptor = LanguageDescriptor.fallbackFor(language),
    private val resolver: StringResolver,
    private val revision: Long = 0L,
) {
    val layoutDirection: LayoutDirection
        get() = if (descriptor.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    val isRtl: Boolean get() = descriptor.isRtl
    val allowsLetterSpacing: Boolean get() = descriptor.allowsLetterSpacing

    /** Resolves `"namespace:nested.key"` (or `"nested.key"` under `"common"`) via Rust `bayaan-i18n`. */
    fun get(key: String, fallback: String? = null): String {
        val resolved = resolver.translate(key)
        return if (resolved == key && fallback != null) fallback else resolved
    }

    /**
     * Convenience lookup with separate [namespace], [key], and explicit [fallback].
     * Kept strictly 3-argument (no default on [fallback]) so 2-argument calls like
     * `strings.get("sheets:verseActions.translation", "Translation")` unambiguously bind to
     * `get(key, fallback)` instead of concatenating `"$namespace:$key"`.
     */
    fun get(namespace: String, key: String, fallback: String?): String =
        get("$namespace:$key", fallback)

    /** Resolves [key] and interpolates `{{var}}` placeholders strictly in Rust. */
    fun format(
        key: String,
        params: Map<String, String>,
        fallback: String? = null,
    ): String {
        val resolved = resolver.translateWith(key, params)
        return if (resolved == key && fallback != null) fallback else resolved
    }

    /** Resolves CLDR pluralized [key] for [count] strictly in Rust. */
    fun plural(
        key: String,
        count: Long,
        params: Map<String, String> = emptyMap(),
        fallback: String? = null,
    ): String {
        val resolved = resolver.translatePlural(key, count, params)
        return if (resolved == key && fallback != null) fallback else resolved
    }

    /** Formats [value] with localized digits & grouping strictly in Rust (`BayaanEngine.formatNumber`). */
    fun formatNumber(value: Long): String = resolver.formatNumber(value)

    fun formatNumber(value: Int): String = formatNumber(value.toLong())

    /** Replaces the ASCII digits in [text] with the language's digits (RN `localizeDigits`). */
    fun localizeDigits(text: String): String = resolver.localizeDigits(text)

    /** `surah:ayah` for display (`٢:٢٥٥` in Arabic). Use [VerseKey.asKeyString] for lookups. */
    fun verseRef(verseKey: VerseKey): String = localizeDigits(verseKey.asKeyString())

    // ── Typed Core Accessors (Strictly 5 `origin/develop` Tabs + Common Strings) ─

    val tabHome: String get() = get("common:tabs.home")
    val tabSurahs: String get() = get("common:tabs.surahs")
    val tabSearch: String get() = get("common:tabs.search")
    val tabCollection: String get() = get("common:tabs.collection")
    val tabSettings: String get() = get("common:tabs.settings")

    val actionCancel: String get() = get("common:actions.cancel")
    val actionSave: String get() = get("common:actions.save")
    val actionDelete: String get() = get("common:actions.delete")
    val actionDone: String get() = get("common:actions.done")
    val actionRetry: String get() = get("common:actions.retry")
    val actionShare: String get() = get("common:actions.share")
    val actionPlay: String get() = get("common:actions.play")
    val actionPause: String get() = get("common:actions.pause")
    val actionDownload: String get() = get("common:actions.download")
    val actionSearch: String get() = get("common:actions.search")
    val actionCopy: String get() = get("common:actions.copy")

    val statusLoading: String get() = get("common:status.loading")
    val statusError: String get() = get("common:status.error")
    val statusOffline: String get() = get("common:status.offline")
    val statusNoResults: String get() = get("common:status.noResults")
    val statusDownloading: String get() = get("common:status.downloading")
    val statusDownloaded: String get() = get("common:status.downloaded")

    val termSurah: String get() = get("common:terms.surah")
    val termAyah: String get() = get("common:terms.ayah")
    val termJuz: String get() = get("common:terms.juz")
    val termPage: String get() = get("common:terms.page")
    val termMushaf: String get() = get("common:terms.mushaf")
    val termReciter: String get() = get("common:terms.reciter")
    val termTranslation: String get() = get("common:terms.translation")
    val termTafseer: String get() = get("common:terms.tafseer")
    val termAdhkar: String get() = get("common:terms.adhkar")
    val termDownloads: String get() = get("common:terms.downloads")
    val languageTitle: String get() = get("common:language.title")

    fun surahCount(count: Int): String = plural(
        key = "common:counts.surahs",
        count = count.toLong(),
    )

    fun ayahCount(count: Int): String = plural(
        key = "common:counts.ayahs",
        count = count.toLong(),
    )

    fun pageLabel(pageNumber: Int): String = format(
        key = "common:labels.pageNumber",
        params = mapOf("number" to formatNumber(pageNumber)),
    )

    fun juzLabel(juzNumber: Int): String = format(
        key = "common:labels.juzNumber",
        params = mapOf("number" to formatNumber(juzNumber)),
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is BayaanStrings) return false
        return language == other.language && revision == other.revision
    }

    override fun hashCode(): Int = 31 * language.hashCode() + revision.hashCode()

    companion object {
        /** Key-passthrough default ONLY for unmounted CompositionLocal lookups. */
        fun unmountedDefault(): BayaanStrings = BayaanStrings(
            language = LanguageCode.EN,
            descriptor = LanguageDescriptor.fallbackFor(LanguageCode.EN),
            resolver = object : StringResolver {
                override fun translate(key: String): String = key
                override fun translateWith(key: String, params: Map<String, String>): String = key
                override fun translatePlural(
                    key: String,
                    count: Long,
                    params: Map<String, String>,
                ): String = key

                override fun formatNumber(value: Long): String = value.toString()
                override fun localizeDigits(text: String): String = text
            },
            revision = 0L,
        )
    }
}

val LocalBayaanStrings = staticCompositionLocalOf<BayaanStrings> {
    BayaanStrings.unmountedDefault()
}

val LocalBayaanFontFamily = staticCompositionLocalOf<FontFamily> {
    FontFamily.SansSerif
}

val LocalLanguageDescriptor = staticCompositionLocalOf<LanguageDescriptor?> {
    null
}

// ── Thin Compose Localization DSL ─────────────────────────────────────────────

@Composable
@ReadOnlyComposable
fun bayaanString(key: String): String = LocalBayaanStrings.current.get(key)

@Composable
@ReadOnlyComposable
fun bayaanString(key: String, params: Map<String, String>): String =
    LocalBayaanStrings.current.format(key, params)

@Composable
@ReadOnlyComposable
fun bayaanPlural(
    key: String,
    count: Long,
    params: Map<String, String> = emptyMap(),
): String = LocalBayaanStrings.current.plural(key, count, params)

@Composable
@ReadOnlyComposable
fun bayaanNumber(value: Long): String = LocalBayaanStrings.current.formatNumber(value)

@Composable
@ReadOnlyComposable
fun bayaanNumber(value: Int): String = LocalBayaanStrings.current.formatNumber(value)
