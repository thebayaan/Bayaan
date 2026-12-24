package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.isDivineNameWord
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafTextWeight
import com.bayaan.nativeapp.ui.theme.BayaanSemantic
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Which word-by-word lines the reader wants (`wbwShowTranslation` / `wbwShowTransliteration`). */
@Immutable
internal data class WordReadingAids(
    val showTranslation: Boolean,
    val showTransliteration: Boolean,
) {
    companion object {
        fun defaultsFor(language: LanguageCode) = WordReadingAids(
            showTranslation = language != LanguageCode.AR,
            showTransliteration = false,
        )
    }
}

/** The saved word-by-word options of [language]; its defaults until they load. */
@Composable
internal fun rememberWordReadingAids(language: LanguageCode): WordReadingAids {
    val context = LocalContext.current
    val aids by produceState(WordReadingAids.defaultsFor(language), context, language) {
        value = WordReadingAids.defaultsFor(language)
        val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
            ?: return@produceState
        val saved = withContext(Dispatchers.IO) {
            runCatching {
                engine.getReadingAidsForLanguage(
                    if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN,
                )
            }.getOrNull()
        } ?: return@produceState
        value = WordReadingAids(
            showTranslation = saved.wbwShowTranslation,
            showTransliteration = saved.wbwShowTransliteration,
        )
    }
    return aids
}

/** The Quran text settings the word screens draw Arabic with; a null [arabicScale] leaves the caller's. */
@Immutable
internal data class StudyTextSettings(
    val script: MushafScript = MushafScript.MADANI_1421,
    val arabicScale: Float? = null,
    val weight: MushafTextWeight = MushafTextWeight.NORMAL,
) {
    fun scaleOr(fontScale: Float): Float = (arabicScale ?: fontScale).coerceIn(0.75f, 1.8f)
}

@Composable
internal fun rememberStudyTextSettings(): StudyTextSettings {
    val repository = LocalBayaanRepository.current ?: return StudyTextSettings()
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val settings by repository.observeAppSettings().collectAsStateWithLifecycle()
    return StudyTextSettings(
        script = prefs.mushafScript,
        arabicScale = prefs.arabicFontScale,
        weight = MushafTextWeight.fromId(settings.arabicTextWeight),
    )
}

/** The colour the reader chose for the names of Allah, or null when the highlight is off. */
@Composable
internal fun rememberAllahNameColor(isDark: Boolean): Color? {
    val repository = LocalBayaanRepository.current ?: return null
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val key = prefs.allahNameHighlightColorKey
    return remember(key, isDark) { key?.let { BayaanSemantic.AllahHighlight.fromId(it).color(isDark) } }
}

/** Whether [text] holds a name the highlight colours. */
internal fun isAllahNameWord(text: String): Boolean =
    runCatching { isDivineNameWord(text) }.getOrDefault(false)

/** The highlight takes the whole word of a divine name, over its tajweed colours. */
internal fun withAllahNameColor(
    formatted: AnnotatedString,
    highlight: Color?,
    isAllahName: (String) -> Boolean = ::isAllahNameWord,
): AnnotatedString = if (highlight != null && isAllahName(formatted.text)) {
    AnnotatedString(formatted.text, SpanStyle(color = highlight))
} else {
    formatted
}
