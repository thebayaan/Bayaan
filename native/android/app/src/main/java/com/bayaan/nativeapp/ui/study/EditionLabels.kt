package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiEditionInstallState
import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.TafseerEdition
import com.bayaan.nativeapp.core.model.TranslationEdition
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.text.Collator
import java.util.Locale

/** A translation's name in the app language (`utils/translationLookup.ts` `getTranslationDisplayName`). */
internal fun translationDisplayName(strings: BayaanStrings, id: String, catalogName: String): String = when (id) {
    "saheeh" -> strings.get("sheets:translationContent.names.saheeh", catalogName)
    "clear-quran" -> strings.get("sheets:translationContent.names.clearQuran", catalogName)
    else -> catalogName
}

/** The editions whose text is on the phone, by the catalogue; empty when it cannot be read. */
internal fun BayaanEngine?.installedTranslationIds(): Set<String> = runCatching {
    this?.listTranslationCatalog(null).orEmpty()
        .filter { it.installState != FfiEditionInstallState.AVAILABLE }
        .mapTo(mutableSetOf()) { it.identifier }
}.getOrDefault(emptySet<String>())

/**
 * The edition whose text the verses show: the first chosen one that is on the phone, else The Clear Quran, as
 * the verse views fall back. [onDevice] is empty until it is known, and the choice then stands.
 */
internal fun shownTranslationId(chosen: List<String>, onDevice: Set<String>): String =
    chosen.firstOrNull { onDevice.isEmpty() || it in onDevice } ?: DEFAULT_TRANSLATION_ID

/**
 * The line under the translation switch: whose text the verses show (`mushafSettings.translationSource` with the
 * edition's name, as `components/MushafSettingsContent.tsx` writes it).
 */
internal fun translationSourceLine(strings: BayaanStrings, id: String, editions: List<TranslationEdition>): String {
    val catalogName = editions.firstOrNull { it.identifier == id }?.englishName ?: id
    val name = translationDisplayName(strings, id, catalogName)
    return strings.format("settings:mushafSettings.translationSource", mapOf("name" to name), fallback = "Using: $name")
}

/** A tafsir's name in the app language (`i18n/tafseer.ts` `getTafseerDisplayName`). */
internal fun tafseerDisplayName(strings: BayaanStrings, id: String, name: String, englishName: String): String =
    strings.get(
        "home:tafseerNames.$id",
        if (strings.isRtl) name.ifBlank { englishName } else englishName.ifBlank { name },
    )

/** A tafsir's language in the app language (`i18n/tafseer.ts` `getTafseerLanguageDisplayName`). */
internal fun tafseerLanguageName(strings: BayaanStrings, editionLanguage: String): String {
    val normalized = editionLanguage.trim().lowercase(Locale.ROOT)
    val code = LanguageCode.entries.firstOrNull { it.englishName.lowercase(Locale.ROOT) == normalized }?.bcp47
        ?: if (normalized == "kurdish") "ku" else normalized
    return strings.get("home:languages.$code", editionLanguage)
}

/** Editions in the app language first, then by shown title (`i18n/tafseer.ts` `compareTafaseer`). */
internal fun sortedTafaseer(strings: BayaanStrings, editions: List<TafseerEdition>): List<TafseerEdition> {
    val appLanguage = setOf(strings.language.bcp47, strings.language.englishName.lowercase(Locale.ROOT))
    val collator = Collator.getInstance(Locale.forLanguageTag(strings.language.bcp47))
    val title = { it: TafseerEdition -> tafseerDisplayName(strings, it.identifier, it.name, it.englishName) }
    return editions.sortedWith(
        compareByDescending<TafseerEdition> { it.language.trim().lowercase(Locale.ROOT) in appLanguage }
            .thenComparator { a, b -> collator.compare(title(a), title(b)) },
    )
}

/** True when the first letter that has a direction is Arabic or Hebrew. */
internal fun startsRightToLeft(text: String): Boolean = text
    .map { Character.getDirectionality(it) }
    .firstOrNull {
        it == Character.DIRECTIONALITY_LEFT_TO_RIGHT ||
            it == Character.DIRECTIONALITY_RIGHT_TO_LEFT ||
            it == Character.DIRECTIONALITY_RIGHT_TO_LEFT_ARABIC
    }
    .let { it != null && it != Character.DIRECTIONALITY_LEFT_TO_RIGHT }
